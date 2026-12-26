#!/bin/sh
lab_major=${1%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$1" ]
echo "listen_addresses='127.0.0.1'" >> "$cluster/postgresql.conf"
sed -i '1i host all all 127.0.0.1/32 scram-sha-256' "$cluster/pg_hba.conf"
restart() {
    pg_ctl -D "$cluster" -l "$work/log" -m fast -w restart > /dev/null
    verify_copy
}
restart
sql "CREATE EXTENSION postgres_fdw; CREATE ROLE clerk LOGIN;
CREATE ROLE courier LOGIN PASSWORD 'fixture'; CREATE TABLE journal(id int PRIMARY KEY);
GRANT SELECT, INSERT ON journal TO clerk"
for side in east west; do
    createdb "$side"
    if [ "$side" = east ]; then missing=41; else missing=42; fi
    PGDATABASE=$side sql "CREATE TABLE orders(id int PRIMARY KEY);
    INSERT INTO orders SELECT i FROM generate_series(1,1000) i WHERE i<>$missing;
    CREATE TABLE fees(id int PRIMARY KEY, cents int);
    INSERT INTO fees SELECT i, i*10 FROM generate_series(1,1000) i;
    CREATE TABLE receipts(id int PRIMARY KEY REFERENCES orders DEFERRABLE INITIALLY DEFERRED);
    GRANT SELECT ON orders, fees, receipts TO courier;
    GRANT INSERT ON receipts TO courier; ANALYZE"
    sql "CREATE SERVER $side FOREIGN DATA WRAPPER postgres_fdw
      OPTIONS(host '127.0.0.1', dbname '$side', connect_timeout '2', use_remote_estimate 'true');
    CREATE USER MAPPING FOR clerk SERVER $side OPTIONS(user 'courier', password 'fixture');
    CREATE SCHEMA $side;
    CREATE FOREIGN TABLE $side.orders(id int) SERVER $side OPTIONS(schema_name 'public');
    CREATE FOREIGN TABLE $side.fees(id int, cents int) SERVER $side OPTIONS(schema_name 'public');
    CREATE FOREIGN TABLE $side.receipts(id int) SERVER $side OPTIONS(schema_name 'public');
    GRANT USAGE ON SCHEMA $side TO clerk;
    GRANT SELECT ON ALL TABLES IN SCHEMA $side TO clerk;
    GRANT INSERT ON $side.receipts, $side.orders TO clerk"
done

clerk() { psql -XAtq -U clerk -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$1"; }
reject() {
    if clerk "$1" > "$work/error" 2>&1 || ! grep -Fq "$2" "$work/error"; then
        cat "$work/error" >&2
        exit 1
    fi
    echo "Rejected: $2"
}
sql "ALTER USER MAPPING FOR clerk SERVER west OPTIONS(SET password 'wrong')"
reject "TABLE west.orders" "password authentication failed for user"
sql "ALTER USER MAPPING FOR clerk SERVER west OPTIONS(SET password 'fixture')"
reject "INSERT INTO west.orders VALUES(42)" "permission denied for table orders"
sql "ALTER SERVER west OPTIONS(ADD port '1')"
reject "TABLE west.orders" "Connection refused"
sql "ALTER SERVER west OPTIONS(DROP port)"

for side in east west; do
    query="SELECT id, cents FROM east.orders JOIN $side.fees USING(id)"
    clerk "EXPLAIN (ANALYZE, VERBOSE, COSTS OFF, TIMING OFF) $query" > "$work/plan"
    cat "$work/plan"
    if [ "$side" = east ]; then
        grep -Eq 'Remote SQL: .* JOIN ' "$work/plan"
        [ "$(grep -c 'Remote SQL:' "$work/plan")" = 1 ]
    else
        grep -Eq 'Hash Join|Merge Join|Nested Loop' "$work/plan"
        [ "$(grep -c 'Remote SQL:' "$work/plan")" = 2 ]
    fi
    clerk "$query ORDER BY id" > "$work/$side"
done
cmp "$work/east" "$work/west"
[ "$(wc -l < "$work/east")" = 999 ]
echo "Identical reports: 999 rows"

# A local statement snapshot can advance while the opened foreign transaction stays fixed.
await_writer() {
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='writer'
        AND state='idle in transaction' AND query LIKE '$1%')"
}
read_pair="SELECT (SELECT count(*) FROM journal), (SELECT count(*) FROM east.receipts)"
open_writer "BEGIN ISOLATION LEVEL READ COMMITTED; SET ROLE clerk; $read_pair;"
await_writer "$read_pair"
clerk "BEGIN; INSERT INTO journal VALUES(39); INSERT INTO east.receipts VALUES(39); COMMIT"
finish_writer "$read_pair; COMMIT; $read_pair;"
[ "$(cat "$work/writer.log")" = '0|0
1|0
1|1' ]
echo "Local|east snapshots: 0|0 1|0 1|1"
sql 'TRUNCATE journal'
PGDATABASE=east sql 'TRUNCATE receipts'

post="INSERT INTO journal VALUES(40); INSERT INTO east.receipts VALUES(40); INSERT INTO west.receipts VALUES(40)"
clerk "BEGIN; $post; ROLLBACK"
counts="SELECT (SELECT count(*) FROM journal), (SELECT count(*) FROM east.receipts), (SELECT count(*) FROM west.receipts)"
[ "$(clerk "$counts")" = '0|0|0' ]
# Disconnect the live remote TCP session while both writes are uncommitted.
open_writer "BEGIN; SET ROLE clerk; $post;"
await_writer 'INSERT INTO west.receipts'
[ "$(sql "SELECT pg_terminate_backend(pid, 2000) FROM pg_stat_activity WHERE datname='west' AND usename='courier'")" = t ]
echo 'TABLE west.receipts;' >&3
exec 3>&-
if wait "$writer"; then exit 1; fi
grep -Eq 'server closed the connection unexpectedly|terminating connection due to administrator command' "$work/writer.log"
[ "$(clerk "$counts")" = '0|0|0' ]
echo "Rollback and lost connection: journal=0 east=0 west=0"

# Try both failure positions with unchanged mappings and serial foreign commits.
for id in 41 42; do
    reject "BEGIN; INSERT INTO journal VALUES($id); INSERT INTO east.receipts VALUES($id);
      INSERT INTO west.receipts VALUES($id); COMMIT" '23503'
    grep -Fq 'remote SQL command: COMMIT' "$work/error"
done
restart
before=$(clerk "$counts")
case "$before" in
    '0|1|0') [ "$(PGDATABASE=east sql 'TABLE receipts')" = 42 ] ;;
    '0|0|1') [ "$(PGDATABASE=west sql 'TABLE receipts')" = 41 ] ;;
    *)
        echo "Unexpected counts $before" >&2
        exit 1
        ;;
esac
echo "Partial journal|east|west=$before"
PGDATABASE=east sql "INSERT INTO orders VALUES(41)"
PGDATABASE=west sql "INSERT INTO orders VALUES(42)"
for attempt in 1 2; do
    clerk "BEGIN;
      INSERT INTO east.receipts VALUES(41),(42) ON CONFLICT DO NOTHING;
      INSERT INTO west.receipts VALUES(41),(42) ON CONFLICT DO NOTHING;
      INSERT INTO journal VALUES(41),(42) ON CONFLICT DO NOTHING; COMMIT"
    for side in east west; do
        [ "$(PGDATABASE=$side sql 'SELECT array_agg(id ORDER BY id) FROM receipts')" = '{41,42}' ]
    done
    [ "$(sql 'SELECT array_agg(id ORDER BY id) FROM journal')" = '{41,42}' ]
    echo "Repair $attempt journal=east=west={41,42}"
done
echo "Verified $1 fdw."
