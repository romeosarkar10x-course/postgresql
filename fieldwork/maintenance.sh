#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) rows=60000 limit=80 ;;
    depot) rows=80000 limit=160 ;;
esac
echo "autovacuum_naptime = '1s'" >> "$cluster/postgresql.conf"
pg_ctl -D "$cluster" -l "$work/log" -m fast -w restart > /dev/null
export PGOPTIONS='-c statement_timeout=20s'
check() {
    [ "$(sql "SELECT $1")" = t ] || {
        echo "$2" >&2
        exit 1
    }
}
check "split_part(current_setting('server_version'),' ',1)='$release'" 'Wrong release.'
sql "CREATE EXTENSION pg_visibility; CREATE EXTENSION pgstattuple;
     CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk;
     CREATE TABLE parcels(id int PRIMARY KEY, label text) WITH
       (autovacuum_vacuum_insert_threshold=-1,autovacuum_analyze_threshold=1000000);
     ALTER TABLE parcels OWNER TO clerk;
     INSERT INTO parcels SELECT i,repeat('a',128) FROM generate_series(1,$rows) i;
     ANALYZE parcels"
PGUSER=clerk psql -Xq -v ON_ERROR_STOP=1 -v threshold="$limit" -f /answer.sql
check "(SELECT count(*)=2 FROM pg_class, LATERAL pg_options_to_table(reloptions)
    WHERE oid='parcels'::regclass AND
      ((option_name='autovacuum_vacuum_threshold' AND option_value::numeric=$limit)
       OR (option_name='autovacuum_vacuum_scale_factor' AND option_value::numeric=0)))" \
    'Expected a fixed per-table vacuum threshold.'
# These ages are data. No counter or catalog changes.
sql "CREATE TABLE watch(xid_age int,mxid_age int,expected text);
     INSERT INTO watch VALUES (0,0,'ok'),(179999999,359999999,'ok'),
       (180000000,0,'xid'),(0,360000000,'mxid'),(199000000,399000000,'both'),
       (201000000,1,'xid'),(1,401000000,'mxid');
     SELECT 'synthetic',xid_age,mxid_age,warning(xid_age,mxid_age) FROM watch"
check "NOT EXISTS(SELECT FROM watch WHERE warning(xid_age,mxid_age) IS DISTINCT FROM expected)" \
    'Expected both independent age warnings at their inclusive boundaries.'

# Generate a real MultiXact with two compatible lockers.
open_writer 'BEGIN; SELECT id FROM parcels WHERE id=1 FOR SHARE;'
sql 'SELECT id FROM parcels WHERE id=1 FOR SHARE' > /dev/null
finish_writer 'COMMIT;'
ages="FROM pg_class WHERE oid='parcels'::regclass"
frozen="SELECT all_frozen FROM pg_visibility_map_summary('parcels')"
observe() {
    sql "SELECT '$1',n_dead_tup,autovacuum_count,age(relfrozenxid),mxid_age(relminmxid),
          ($frozen),pg_relation_size(oid)/current_setting('block_size')::int
          FROM pg_class JOIN pg_stat_user_tables ON oid=relid WHERE oid='parcels'::regclass"
}
echo 'phase|estimated_dead|autovacuums|xid_age|mxid_age|frozen_pages|heap_pages'
observe initial
check "(SELECT mxid_age(relminmxid)>0 AND age(relfrozenxid)>0 $ages)" 'Expected both ages to advance.'
open_writer "BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT count(*) FROM parcels;"
oldest="FROM pg_stat_activity WHERE datname=current_database() AND backend_xmin IS NOT NULL
    AND pid<>pg_backend_pid() ORDER BY age(backend_xmin) DESC,xact_start LIMIT 1"
reader=$(sql "SELECT pid $oldest")
check "EXISTS(SELECT FROM pg_stat_activity WHERE pid=$reader AND application_name='writer')" 'Wrong oldest reader.'
sql "DELETE FROM parcels WHERE id%10=0 AND id/10 <= $((limit + 1))"
fresh=$(sql 'SELECT count(*) FROM parcels')
[ "$fresh" = "$((rows - limit - 1))" ]
await_sql "SELECT autovacuum_count>0 FROM pg_stat_user_tables WHERE relname='parcels'"
observe pinned
sql "SELECT pid,backend_xmin,age(backend_xmin),state $oldest"
check "(SELECT pid=$reader $oldest) AND
       (SELECT n_dead_tup=$((limit + 1)) FROM pg_stat_user_tables WHERE relname='parcels')
       AND ($frozen)=0" 'Expected retained versions.'
# Keep the second vacuum under manual control.
sql 'ALTER TABLE parcels SET (autovacuum_enabled=false)'
finish_writer 'SELECT count(*) FROM parcels; ROLLBACK;'
[ "$(cat "$work/writer.log")" = "$rows
$rows" ]
echo "Old snapshot retained $rows rows across delete. Fresh reader saw $fresh."
check "NOT EXISTS(SELECT FROM pg_stat_activity WHERE pid=$reader AND backend_xmin IS NOT NULL)" 'Snapshot still pinned.'
PGOPTIONS="$PGOPTIONS -c vacuum_cost_delay=2ms -c vacuum_cost_limit=8" sql 'VACUUM (FREEZE, INDEX_CLEANUP ON) parcels' &
vac=$!
progress="FROM pg_stat_progress_vacuum WHERE relid='parcels'::regclass AND heap_blks_scanned>0"
await_sql "SELECT EXISTS(SELECT $progress)"
sql "SELECT 'freeze',pid,phase,heap_blks_scanned,heap_blks_total $progress"
wait "$vac"
observe released
check "(SELECT n_dead_tup=0 FROM pg_stat_user_tables WHERE relname='parcels')
       AND (SELECT count(*)=$rows-$limit-1 FROM parcels)
       AND (SELECT mxid_age(relminmxid)=0 AND age(relfrozenxid)<=1 AND
          ($frozen)=pg_relation_size(oid)/current_setting('block_size')::int $ages)" 'Incomplete freeze or cleanup.'

sql 'ALTER TABLE parcels RESET (autovacuum_enabled)'

# Sample the table lock from separate, short transactions so concurrent
# reindex can drain old snapshots. Start sampling before sending the command.
measure() {
    label=$1 mode=$2 command=$3
    sql "DROP TABLE IF EXISTS cargo;
         CREATE TABLE cargo(id int,label text) WITH (autovacuum_enabled=false);
         INSERT INTO cargo SELECT i,repeat(md5(i::text),5) FROM generate_series(1,$rows) i;
         CREATE UNIQUE INDEX cargo_id ON cargo(id);
         DELETE FROM cargo WHERE id%4<>0"
    sizes="SELECT pg_relation_size('cargo'),pg_relation_size('cargo_id'),free_space FROM pgstattuple('cargo')"
    before=$(sql "$sizes")
    heap=${before%%|*}
    rest=${before#*|}
    idx=${rest%%|*}
    PGAPPNAME=maintain psql -XAtq -v ON_ERROR_STOP=1 < "$work/command" > "$work/time" &
    job=$!
    exec 5> "$work/command"
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='maintain')"
    pid=$(sql "SELECT pid FROM pg_stat_activity WHERE application_name='maintain'")
    psql -XAtq -v ON_ERROR_STOP=1 5>&- > "$work/locks" << SQL &
SELECT extract(epoch FROM clock_timestamp())*1000,
  EXISTS(SELECT FROM pg_locks WHERE pid=$pid AND relation='cargo'::regclass AND granted AND mode='$mode')
WHERE EXISTS(SELECT FROM pg_stat_activity WHERE pid=$pid)
\watch interval=0.001 min_rows=1
SQL
    sampler=$!
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE query LIKE 'SELECT extract(epoch FROM clock_timestamp())%')"
    cat >&5 << SQL
SELECT clock_timestamp() AS started \gset
$command;
SELECT extract(epoch FROM clock_timestamp()-:'started'::timestamptz)*1000;
SQL
    exec 5>&-
    wait "$job"
    wait "$sampler"
    span=$(awk -F'|' '$2=="t" {if (!first) first=$1; last=$1}
        END {if (last<=first) exit 1; printf "%.3f",last-first}' "$work/locks") || {
        echo "Insufficient $mode samples during $label." >&2
        exit 1
    }
    echo "$label|$mode|$span|$(cat "$work/time")|$before|$(sql "$sizes")"
    check "(SELECT count(*)=$rows/4 AND bool_and(id BETWEEN 1 AND $rows AND id%4=0
        AND label=repeat(md5(id::text),5)) FROM cargo)
        AND (SELECT indisvalid AND indisunique FROM pg_index WHERE indexrelid='cargo_id'::regclass)" 'Lost cargo.'
    case "$label" in
        vacuum) result="table_len=$heap AND free_space>${rest#*|} AND dead_tuple_count=0" ;;
        analyze) result="table_len=$heap AND pg_relation_size('cargo_id')=$idx AND
             EXISTS(SELECT FROM pg_stats WHERE tablename='cargo' AND attname='id')" ;;
        reindex) result="table_len=$heap AND pg_relation_size('cargo_id')<$idx" ;;
        *) result="table_len<$heap AND pg_relation_size('cargo_id')<$idx" ;;
    esac
    check "($result) FROM pgstattuple('cargo')" "Unexpected space or statistics after $label."
}
echo 'operation|table_lock|sample_span_ms|elapsed_ms|heap_before|index_before|free_before|heap_after|index_after|free_after'
mkfifo "$work/command"
rows=$((rows * 4))
measure vacuum ShareUpdateExclusiveLock 'VACUUM (TRUNCATE OFF) cargo'
measure analyze ShareUpdateExclusiveLock 'ANALYZE cargo'
measure cluster AccessExclusiveLock 'CLUSTER cargo USING cargo_id'
measure full AccessExclusiveLock 'VACUUM FULL cargo'
measure reindex ShareUpdateExclusiveLock 'REINDEX INDEX CONCURRENTLY cargo_id'
echo "Verified $release $site maintenance."
