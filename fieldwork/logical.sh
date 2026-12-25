#!/bin/bash
set -euo pipefail
[[ ${MIGRATION_DRILL:-} == disposable ]] || exit 2
if ! [[ $DRILL_ROWS =~ ^[1-9][0-9]{3,5}$ ]] || ((DRILL_ROWS > 500000)); then
    echo 'Choose DRILL_ROWS from 1000 to 500000.' >&2
    exit 2
fi

sql() {
    psql -XqAtw -v ON_ERROR_STOP=1 -h "$1" -d market "${@:2}"
}
app() { sql "$endpoint" -U cashier "$@"; }
await_state() {
    for attempt in {1..150}; do
        if [[ $(sql "$1" -c "$2") == t ]]; then return; fi
        sleep .2
    done
    echo "Timed out on $1 waiting for $2" >&2
    exit 1
}

for host in source destination; do
    createdb -w -h "$host" market
    sql "$host" << 'SQL'
\getenv pass PGPASSWORD
CREATE ROLE cashier NOLOGIN PASSWORD :'pass';
SQL
    major=$(sql "$host" -c "SELECT current_setting('server_version_num')::int / 10000")
    [[ "$host:$major" == source:17 || "$host:$major" == destination:18 ]]
done

endpoint=source
sql source -v rows="$DRILL_ROWS" << 'SQL'
ALTER ROLE cashier LOGIN;
CREATE TABLE payments (id bigint GENERATED ALWAYS AS IDENTITY, cents integer NOT NULL CHECK (cents > 0));
GRANT SELECT, INSERT, UPDATE, DELETE ON payments TO cashier;
INSERT INTO payments (cents) SELECT n FROM generate_series(1,:rows) n;
CREATE PUBLICATION checkout FOR TABLE payments;
SQL
if app -c 'UPDATE payments SET cents=42 WHERE id=1' 2> denial; then exit 1; fi
grep -q 'does not have a replica identity' denial
sql source -c 'ALTER TABLE payments ADD PRIMARY KEY (id)'
echo 'Update rejected without replica identity. Primary key installed.'

pg_dump -w -h source -d market --schema-only --no-publications | sql destination
sql destination << 'SQL'
\getenv pass PGPASSWORD
SELECT format('CREATE SUBSCRIPTION checkout CONNECTION %L PUBLICATION checkout',
    'host=source dbname=market user=postgres password=' || :'pass') \gexec
SQL
app -c 'INSERT INTO payments (cents) VALUES (80)'
await_state destination "SELECT count(*)=1 AND bool_and(srsubstate='r') FROM pg_subscription_rel"
await_state destination "SELECT EXISTS (SELECT FROM payments WHERE id=$((DRILL_ROWS + 1)) AND cents=80)"
echo "$DRILL_ROWS seed payments copied and concurrent sale visible on 18."

# Ship compatible DDL separately before the writer uses the new column.
for host in destination source; do
    sql "$host" -c 'ALTER TABLE payments ADD COLUMN counter text'
done
app << 'SQL'
UPDATE payments SET cents=42, counter='east' WHERE id=1;
DELETE FROM payments WHERE id=2;
SQL

# Hold a real transaction open across the login fence.
coproc SALE { app; }
writer=$SALE_PID
echo "BEGIN; INSERT INTO payments (cents,counter) VALUES (90,'west') RETURNING id;" >&"${SALE[1]}"
read -rt 10 last <&"${SALE[0]}"
[[ $last == $((DRILL_ROWS + 2)) ]]
# A cancelled order consumes an ID above the highest committed payment.
app -c 'BEGIN; INSERT INTO payments (cents) VALUES (99); ROLLBACK;'
sql source -c 'ALTER ROLE cashier NOLOGIN'
if app -c 'SELECT 1' 2> denial; then exit 1; fi
grep -q 'not permitted to log in' denial
echo 'COMMIT;' >&"${SALE[1]}"
echo '\q' >&"${SALE[1]}"
wait "$writer"
await_state source "SELECT NOT EXISTS (SELECT FROM pg_stat_activity WHERE usename='cashier')"
echo "PostgreSQL 17 refused new sessions. In-flight sale $last committed and writer disconnected."

await_state destination "SELECT EXISTS (SELECT FROM payments WHERE id=$last AND counter='west')"
for host in source destination; do
    sql "$host" -c 'COPY (SELECT * FROM payments ORDER BY id) TO STDOUT' > "$host.rows"
done
cmp source.rows destination.rows
[[ $(wc -l < source.rows) == $((DRILL_ROWS + 1)) ]]
echo "Final commit visible and all $((DRILL_ROWS + 1)) rows match."
sql destination -c 'DROP SUBSCRIPTION checkout'
[[ $(sql source -c "SELECT count(*) FROM pg_replication_slots WHERE slot_name='checkout'") == 0 ]]

[[ $(sql destination -c 'SELECT is_called FROM payments_id_seq') == f ]]
value=$(sql source -c 'SELECT last_value FROM payments_id_seq WHERE is_called')
[[ $value == $((last + 1)) ]]
sql destination -c "SELECT setval('payments_id_seq',$value,true)" > /dev/null
sql destination -c 'ALTER ROLE cashier LOGIN'
endpoint=destination
next=$(app -c "INSERT INTO payments (cents,counter) VALUES (100,'north') RETURNING id")
[[ $next == $((value + 1)) ]]
[[ $(app -c "SELECT cents FROM payments WHERE id=$next") == 100 ]]
[[ $(sql source -c 'SELECT max(id) FROM payments') == "$last" ]]
echo "Sequence advanced from unused to $value. PostgreSQL 18 accepted payment $next. Source remains fenced."
