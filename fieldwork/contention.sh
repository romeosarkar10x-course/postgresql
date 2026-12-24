#!/bin/sh
. /fieldwork/cluster.sh
sql "CREATE TABLE jobs(id int PRIMARY KEY,claimed boolean DEFAULT false);
INSERT INTO jobs(id) VALUES(1),(2)"
open_writer "BEGIN; SELECT * FROM jobs WHERE id=1 FOR UPDATE;"
[ "$(sql 'SELECT id FROM jobs ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED')" = 2 ]
wait_for_block() {
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='queue' AND cardinality(pg_blocking_pids(pid))>0)"
    sql "SELECT pid,wait_event,pg_blocking_pids(pid) FROM pg_stat_activity WHERE application_name='queue'"
}
PGAPPNAME=queue psql -Xq -v ON_ERROR_STOP=1 -c "UPDATE jobs SET claimed=true WHERE id=1" &
other=$!
wait_for_block
finish_writer 'COMMIT;'
wait "$other"
sql "BEGIN; SAVEPOINT checkout; UPDATE jobs SET claimed=true WHERE id=2; ROLLBACK TO checkout; COMMIT;"
[ "$(sql 'SELECT array_agg(id) FROM jobs WHERE claimed')" = '{1}' ]
open_writer 'BEGIN; SELECT * FROM jobs WHERE id=1 FOR UPDATE;'
PGAPPNAME=queue psql -Xq -v VERBOSITY=verbose -v ON_ERROR_STOP=1 -c 'BEGIN; SELECT * FROM jobs WHERE id=2 FOR UPDATE; SELECT * FROM jobs WHERE id=1 FOR UPDATE; COMMIT;' > "$work/other" 2>&1 &
other=$!
wait_for_block
finish_writer 'SELECT * FROM jobs WHERE id=2 FOR UPDATE; COMMIT;' || true
wait "$other" || true
grep '40P01' "$work/other" "$work/writer.log"
sql "CREATE TABLE duty(id int PRIMARY KEY,active boolean); INSERT INTO duty VALUES(1,true),(2,true)"
open_writer 'BEGIN ISOLATION LEVEL SERIALIZABLE; SELECT count(*) FROM duty WHERE active;'
sql "BEGIN ISOLATION LEVEL SERIALIZABLE; SELECT count(*) FROM duty WHERE active; UPDATE duty SET active=false WHERE id=2; COMMIT;"
echo 'UPDATE duty SET active=false WHERE id=1; COMMIT;' >&3
exec 3>&-
wait "$writer" && exit 1
grep '40001' "$work/writer.log"
# One bounded retry reads a fresh snapshot and re-evaluates the business rule.
sql "BEGIN ISOLATION LEVEL SERIALIZABLE; UPDATE duty SET active=false WHERE id=1 AND (SELECT count(*) FROM duty WHERE active)>1; COMMIT;"
[ "$(sql 'SELECT array_agg(id) FROM duty WHERE active')" = '{1}' ]
echo 'Exactly one job claimed and one clerk on duty.'
