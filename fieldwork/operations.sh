#!/bin/sh
. /fieldwork/cluster.sh
sql "CREATE ROLE keeper; CREATE ROLE east LOGIN; CREATE ROLE west LOGIN;
CREATE SCHEMA port AUTHORIZATION keeper; GRANT USAGE ON SCHEMA port TO east,west;
SET ROLE keeper;
ALTER DEFAULT PRIVILEGES IN SCHEMA port GRANT SELECT,INSERT,UPDATE ON TABLES TO east,west;
CREATE TABLE port.sales(id int PRIMARY KEY, tenant name, coins int);
INSERT INTO port.sales VALUES(1,'east',10),(2,'west',20);
ALTER TABLE port.sales ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON port.sales USING (tenant=current_user) WITH CHECK(tenant=current_user);
RESET ROLE; ALTER ROLE east SET search_path=pg_catalog,port; ALTER ROLE west SET search_path=pg_catalog,port;"
for role in east west; do
    [ "$(PGUSER=$role sql 'SELECT array_agg(tenant) FROM sales')" = "{$role}" ]
    if PGUSER=$role psql -X -v VERBOSITY=verbose -c "INSERT INTO sales VALUES(3,'other',5)" 2> "$work/error"; then exit 1; fi
    grep 42501 "$work/error"
    if PGUSER=$role psql -X -v VERBOSITY=verbose -c 'SELECT * FROM pg_authid' 2> "$work/error"; then exit 1; fi
    grep 42501 "$work/error"
done
psql -X -c '\dp port.sales'
pg_dump -Fc -f "$work/dump"
createdb restored
pg_restore -e -d restored "$work/dump"
[ "$(PGDATABASE=restored PGUSER=east sql 'SELECT sum(coins) FROM sales')" = 10 ]
open_writer 'BEGIN ISOLATION LEVEL REPEATABLE READ; TABLE port.sales;'
start=$(sql 'SELECT pg_current_wal_insert_lsn()')
sql 'UPDATE port.sales SET coins=coins+1'
sql 'VACUUM (VERBOSE,FREEZE) port.sales'
sql "SELECT age(relfrozenxid),pg_wal_lsn_diff(pg_current_wal_insert_lsn(),'$start') FROM pg_class WHERE oid='port.sales'::regclass"
finish_writer 'SELECT sum(coins) FROM port.sales; COMMIT;'
grep -x 30 "$work/writer.log"
sql 'VACUUM (VERBOSE,FREEZE) port.sales'
sql 'CHECKPOINT'
sql "SELECT age(relfrozenxid),checkpoint_lsn FROM pg_class CROSS JOIN pg_control_checkpoint() WHERE oid='port.sales'::regclass"
sql "ALTER ROLE west CONNECTION LIMIT 1"
PGUSER=west PGAPPNAME=busy psql -Xq -c "SELECT pg_sleep(30)" > /dev/null 2>&1 &
busy=$!
await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='busy' AND wait_event='PgSleep')"
if PGUSER=west sql 'SELECT 1' 2> "$work/full"; then exit 1; fi
grep 'too many connections' "$work/full"
sql "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name='busy'"
wait "$busy" || true
PGUSER=west sql 'TABLE sales'
pg_basebackup -D "$work/standby" -X stream -R --checkpoint=fast
pg_ctl -D "$work/standby" -o "-p 5433" -l "$work/replica" -w start
await_sql "SELECT EXISTS(SELECT FROM pg_stat_replication WHERE state='streaming')"
PGPORT=5433 sql 'SELECT pg_wal_replay_pause()'
sql "INSERT INTO port.sales VALUES (3,'east',9)"
target=$(sql 'SELECT pg_current_wal_flush_lsn()')
PGPORT=5433 sql "SELECT pg_wal_lsn_diff('$target',pg_last_wal_replay_lsn()),sum(coins) FROM port.sales"
[ "$(PGPORT=5433 sql 'SELECT sum(coins) FROM port.sales')" = 32 ]
PGPORT=5433 sql 'SELECT pg_wal_replay_resume()'
PGPORT=5433 await_sql "SELECT pg_last_wal_replay_lsn()>='$target'"
pg_ctl -D "$cluster" -m fast -w stop
pg_ctl -D "$work/standby" -w promote
[ "$(PGPORT=5433 sql 'SELECT sum(coins) FROM port.sales')" = 41 ]
PGPORT=5433 sql "INSERT INTO port.sales VALUES(4,'west',2); TABLE port.sales"
echo 'Restored tenant view, caught up and promoted after fencing the primary.'
