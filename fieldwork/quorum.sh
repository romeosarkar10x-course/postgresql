#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
case "$site" in
    harbour) n=500 ;;
    depot) n=1200 ;;
esac
export PGOPTIONS='-c statement_timeout=25s'
sql "CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk;
CREATE EXTENSION pgstattuple;
CREATE TABLE receipts(id int PRIMARY KEY);
CREATE TABLE history WITH (autovacuum_enabled=false) AS
    SELECT id,repeat('x',300) AS note FROM generate_series(1,$n) id"
PGUSER=clerk psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
[ "$(sql "SELECT route('0/F','0/F','0/10'), route('1/0','0/FFFFFFFF','1/0'),
    route('0/10','0/F',NULL), route(NULL,'1/0','1/0'), route('0/F',NULL,'0/10')")" = 'leaf|relay|primary|primary|relay' ] || {
    echo 'Incorrect replay route.' >&2
    exit 1
}

cleanup_nodes() {
    for node in leaf relay west; do
        pg_ctl -D "$work/$node" -m immediate -w stop > /dev/null 2>&1 || true
    done
    cleanup
}
trap cleanup_nodes EXIT
pg_basebackup -D "$work/base" -X stream --checkpoint=fast
standby() {
    dir=$work/$1
    cp -r "$work/base" "$dir"
    touch "$dir/standby.signal"
    cat >> "$dir/postgresql.conf" << CONFIG
port = $2
primary_conninfo = 'host=$work port=$3 user=postgres application_name=$1'
wal_receiver_status_interval = '1s'
max_standby_streaming_delay = '100ms'
CONFIG
    pg_ctl -D "$dir" -l "$work/$1.log" -w start
    PGPORT=$3 await_sql "SELECT EXISTS(SELECT FROM pg_stat_replication WHERE application_name='$1' AND state='streaming')"
}
standby relay 5433 5432
standby west 5434 5432
standby leaf 5435 5433

# A running query holds a snapshot without a buffer pin during the sleep.
report() {
    PGPORT=5434 PGAPPNAME=report psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose \
        -c 'SELECT count(*), pg_sleep(20) FROM history' > "$work/report" 2>&1 &
    reader=$!
    PGPORT=5434 await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='report'
        AND wait_event='PgSleep' AND backend_xmin IS NOT NULL)"
}
churn() {
    sql "UPDATE history SET note=repeat('$1',300)"
    sql 'VACUUM (TRUNCATE false) history'
    sql "SELECT tuple_count,dead_tuple_count,dead_tuple_len FROM pgstattuple('history')"
}
report
[ "$(churn a)" = "$n|0|0" ]
if wait "$reader"; then exit 1; fi
grep -F '40001: canceling statement due to conflict with recovery' "$work/report"
PGPORT=5434 await_sql "SELECT confl_snapshot=1 FROM pg_stat_database_conflicts WHERE datname='postgres'"
echo 'feedback=off conflicts=1 dead=0'
PGPORT=5434 sql 'ALTER SYSTEM SET hot_standby_feedback=on'
PGPORT=5434 sql 'SELECT pg_reload_conf()'
report
xmin=$(PGPORT=5434 sql "SELECT backend_xmin FROM pg_stat_activity WHERE application_name='report'")
await_sql "SELECT backend_xmin='$xmin' FROM pg_stat_replication WHERE application_name='west'"
held=$(churn b)
bytes=${held##*|}
[ "$held" = "$n|$n|$bytes" ] && [ "$bytes" -gt 0 ] || exit 1
mark=$(sql 'SELECT pg_current_wal_flush_lsn()')
PGPORT=5434 await_sql "SELECT pg_last_wal_replay_lsn()>='$mark'"
[ "$(PGPORT=5434 sql "SELECT pg_cancel_backend(pid) FROM pg_stat_activity WHERE application_name='report' AND wait_event='PgSleep'")" = t ]
if wait "$reader"; then exit 1; fi
grep -F '57014: canceling statement due to user request' "$work/report"
await_sql "SELECT age(backend_xmin)<age('$xmin'::xid) FROM pg_stat_replication WHERE application_name='west'"
sql 'VACUUM (TRUNCATE false) history'
[ "$(sql "SELECT dead_tuple_count FROM pgstattuple('history')")" = 0 ]
echo "feedback=on xmin=$xmin dead=$n bytes=$bytes released_dead=0"

pause() {
    PGPORT=$1 sql 'SELECT pg_wal_replay_pause()'
    PGPORT=$1 await_sql "SELECT pg_get_wal_replay_pause_state()='paused'"
}
resume() { PGPORT=$1 sql 'SELECT pg_wal_replay_resume()'; }
policy() {
    sql "ALTER SYSTEM SET synchronous_standby_names='$1 (relay, west)'"
    sql 'SELECT pg_reload_conf()'
    await_sql "SELECT current_setting('synchronous_standby_names')='$1 (relay, west)'"
    await_sql "SELECT string_agg(sync_state,',' ORDER BY application_name)='$2' FROM pg_stat_replication"
}
# Time only COMMIT. The client log is separate from every database.
sale() {
    PGAPPNAME=till psql -Xq -v ON_ERROR_STOP=1 > "$work/time" << SQL
BEGIN;
SET LOCAL synchronous_commit='$2';
INSERT INTO receipts VALUES ($1);
\timing on
COMMIT;
SQL
}
ack() {
    ms=$(awk '/^Time:/ {print $2}' "$work/time")
    awk -v ms="$ms" 'BEGIN {exit !(ms>0)}'
    echo "$1" >> "$work/ledger"
    echo "ack=$1 mode=$2 commit_ms=$ms"
}
blocked_sale() {
    pause 5433
    sale "$1" remote_apply &
    till=$!
    await_sql "SELECT wait_event='SyncRep' FROM pg_stat_activity WHERE application_name='till'"
    PGPORT=5434 await_sql "SELECT EXISTS(SELECT FROM receipts WHERE id=$1)"
    sleep .2
    [ "$(sql "SELECT wait_event FROM pg_stat_activity WHERE application_name='till'")" = SyncRep ]
    echo "waiting=$1 SyncRep west_applied=true"
    resume 5433
    wait "$till"
    ack "$1" "$2"
}
policy 'FIRST 1' sync,potential
blocked_sale 1 FIRST1
PGPORT=5435 await_sql "SELECT max(id)=1 FROM receipts"
policy 'ANY 1' quorum,quorum
pause 5433
pause 5435
sale 2 remote_apply
ack 2 ANY1
[ "$(PGPORT=5434 sql 'SELECT max(id) FROM receipts')" = 2 ]
required=$(sql 'SELECT pg_current_wal_flush_lsn()')
# The relay can forward WAL before replaying it.
PGPORT=5435 await_sql "SELECT pg_last_wal_receive_lsn()>='$required'"
route() {
    relay=$(PGPORT=5433 sql 'SELECT pg_last_wal_replay_lsn()')
    leaf=$(PGPORT=5435 sql 'SELECT pg_last_wal_replay_lsn()')
    received=$(PGPORT=5435 sql 'SELECT pg_last_wal_receive_lsn()')
    target=$(sql "SELECT route('$required','$leaf','$relay')")
    [ "$target" = "$1" ]
    for port in 5433 5435; do
        expected=1
        if [ "$target" = leaf ] || { [ "$target" = relay ] && [ "$port" = 5433 ]; }; then expected=2; fi
        [ "$(PGPORT=$port sql 'SELECT max(id) FROM receipts')" = "$expected" ]
    done
    [ "$(PGPORT=$2 sql 'SELECT max(id) FROM receipts')" = 2 ]
    echo "required=$required relay=$relay leaf=$leaf leaf_received=$received route=$target"
}
route primary 5432
resume 5433
PGPORT=5433 await_sql "SELECT pg_last_wal_replay_lsn()>='$required'"
route relay 5433
resume 5435
PGPORT=5435 await_sql "SELECT pg_last_wal_replay_lsn()>='$required'"
route leaf 5435
policy 'ANY 2' quorum,quorum
blocked_sale 3 ANY2
PGPORT=5435 await_sql 'SELECT max(id)=3 FROM receipts'

# Isolate the primary, then lose it immediately after a local acknowledgement.
for node in leaf relay west; do pg_ctl -D "$work/$node" -w stop; done
await_sql 'SELECT count(*)=0 FROM pg_stat_replication'
sale 4 local
ack 4 local
pg_ctl -D "$cluster" -m immediate -w stop
pg_ctl -D "$work/west" -l "$work/west.log" -w start
pg_ctl -D "$work/west" -w promote
[ "$(paste -sd, "$work/ledger")" = 1,2,3,4 ]
survived=$(PGPORT=5434 sql "SELECT string_agg(id::text,',' ORDER BY id) FROM receipts WHERE NOT pg_is_in_recovery()")
[ "$survived" = 1,2,3 ]
echo "Verified $release $site west=1,2,3 missing=4."
