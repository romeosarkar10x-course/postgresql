#!/bin/sh
. /fieldwork/cluster.sh
rows=${DRILL_ROWS:-25}
case "$rows" in
    0* | *[!0-9]*) exit 2 ;;
esac
[ "$rows" -ge 2 ] && [ "$rows" -le 10000 ] || exit 2

pg_ctl -D "$cluster" -l "$work/log" -o '-c max_connections=3 -c superuser_reserved_connections=1' -w restart
sql "CREATE ROLE clerk LOGIN;
CREATE TABLE orders(id integer PRIMARY KEY, charges integer NOT NULL DEFAULT 0);
INSERT INTO orders(id) SELECT generate_series(1,$rows);
GRANT SELECT,UPDATE ON orders TO clerk"
replicas=2
ordinary=$(sql 'SELECT current_setting($$max_connections$$)::int -
    current_setting($$superuser_reserved_connections$$)::int - current_setting($$reserved_connections$$)::int')
capacity=$((ordinary / replicas))
[ "$capacity" = 1 ]
echo "$rows orders, $ordinary ordinary connections / $replicas app replicas = $capacity per pool"

# The first replica holds its only connection while processing the last order.
PGUSER=clerk open_writer "BEGIN; SELECT * FROM orders WHERE id=$rows FOR UPDATE;"
# A one-slot pool on the second replica. Check out by sending BEGIN, return
# only after reading the COMMIT or ROLLBACK acknowledgment on the same pipe.
mkfifo "$work/request" "$work/result"
PGUSER=clerk PGAPPNAME=pool PGOPTIONS='-c statement_timeout=10s' psql -XAtq 3>&- < "$work/request" > "$work/result" 2> "$work/errors" &
pool=$!
# Close the inherited writer input (fd 3) in the pool process above so the writer can drain independently.
exec 5> "$work/request"
exec 6< "$work/result"
send() {
    printf '%s;\n\\echo :SQLSTATE\n' "$1" >&5
}
receive() {
    if ! IFS= read -r result <&6 || [ "$result" != "$1" ]; then
        echo "Expected $1, received ${result:-EOF}" >&2
        cat "$work/errors" >&2
        exit 1
    fi
}
execute() {
    send "$1"
    receive 00000
}
check_value() {
    send "$1"
    receive "$2"
    receive 00000
}
execute BEGIN
backend=$(sql "SELECT pid FROM pg_stat_activity WHERE application_name='pool' AND usename='clerk'")
check_value 'SELECT pg_backend_pid()' "$backend"
execute "SET market.tenant='east'"
execute COMMIT
execute BEGIN
check_value 'SHOW market.tenant' east
echo "Backend $backend leaked tenant east to the next request"
execute COMMIT
execute 'DISCARD ALL'
execute BEGIN
execute "SET LOCAL market.tenant='west'"
check_value 'SHOW market.tenant' west
execute COMMIT
execute BEGIN
check_value "SELECT pg_backend_pid(),coalesce(current_setting('market.tenant',true),'')" "$backend|"
execute COMMIT
echo "Backend $backend cleared the transaction-local tenant"

execute BEGIN
execute "UPDATE orders SET charges=charges+1 WHERE id=1"
send 'SELECT pg_sleep(30)'
await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE pid=$backend AND wait_event='PgSleep')"
if PGUSER=clerk psql -Xq -v VERBOSITY=verbose -c 'SELECT 1' 2> "$work/overflow"; then exit 1; fi
grep 'remaining connection slots are reserved' "$work/overflow"
# Open a fresh administrative connection after ordinary admission failed.
[ "$(sql "SELECT count(*) FROM pg_stat_activity WHERE usename='clerk' AND state IN ('active','idle in transaction')")" = "$ordinary" ]
[ "$(sql "SELECT pg_cancel_backend($backend)")" = t ]
receive 57014
execute ROLLBACK
grep 'canceling statement due to user request' "$work/errors"
echo "Fresh administrator canceled backend $backend with $ordinary ordinary slots occupied (57014)"
execute BEGIN
execute "SET LOCAL statement_timeout='150ms'"
send 'SELECT pg_sleep(5)'
receive 57014
execute ROLLBACK
grep 'canceling statement due to statement timeout' "$work/errors"

# Only retry a known lock timeout, and retry the entire transaction.
charge() {
    for attempt in 1 2 3; do
        started=$(date +%s%3N)
        execute BEGIN
        execute "SET LOCAL lock_timeout='100ms'"
        execute 'UPDATE orders SET charges=charges+1 WHERE id=1'
        send "UPDATE orders SET charges=charges+1 WHERE id=$rows"
        IFS= read -r state <&6
        echo "Attempt $attempt SQLSTATE $state after $(($(date +%s%3N) - started)) ms"
        case "$state" in
            00000)
                execute COMMIT
                return 0
                ;;
            55P03) execute ROLLBACK ;;
            *)
                cat "$work/errors" >&2
                exit 1
                ;;
        esac
        if [ "$attempt" -lt 3 ]; then sleep "0.${attempt}"; fi
    done
}
charge
[ "$state" = 55P03 ]
[ "$(sql 'SELECT sum(charges) FROM orders')" = 0 ]
echo 'Retry limit reached with no partial charges. Releasing blocker for a new request.'
finish_writer 'COMMIT;'
charge
[ "$state" = 00000 ]
execute BEGIN
check_value "SELECT pg_backend_pid(),count(*),sum(charges),count(*) FILTER(WHERE charges=1 AND id IN (1,$rows)) FROM orders" "$backend|$rows|2|2"
execute COMMIT
exec 5>&-
wait "$pool"
exec 6<&-
echo "Backend $backend recovered. Orders 1 and $rows charged exactly once each."
