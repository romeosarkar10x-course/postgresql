#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) start=40 step=3 ;;
    depot) start=125 step=11 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "$release $site start=$start step=$step"
sql "CREATE EXTENSION pg_buffercache;
     CREATE EXTENSION pg_walinspect;
     CREATE TABLE stock(units integer) WITH (autovacuum_enabled=false);
     INSERT INTO stock VALUES ($start);
     CREATE TABLE spans(stage text,lo pg_lsn,hi pg_lsn)"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
check() {
    [ "$(sql "SELECT ($1) IS TRUE")" = t ] || {
        echo "$2"
        exit 1
    }
}
check "current_setting('fsync')='on' AND current_setting('full_page_writes')='on'
       AND current_setting('synchronous_commit')='on'" 'Expected synchronous WAL and full-page writes.'
target="reldatabase=(SELECT oid FROM pg_database WHERE datname=current_database())
        AND reltablespace=(SELECT dattablespace FROM pg_database WHERE datname=current_database())
        AND relfilenode=pg_relation_filenode('stock') AND relforknumber=0 AND relblocknumber=0"
sample() {
    echo "$1 buffer_id|dirty"
    sql 'TABLE resident'
    check "NOT EXISTS (WITH actual AS (SELECT buffer_id,dirty FROM resident),
           expected AS (SELECT bufferid,isdirty FROM pg_buffercache WHERE $target)
           (TABLE actual EXCEPT ALL TABLE expected) UNION ALL (TABLE expected EXCEPT ALL TABLE actual))" \
        'Expected current stock buffer and dirty flag.'
    check "(SELECT count(*)=0 FROM resident) AND '$2'='absent' OR
           (SELECT count(*)=1 AND bool_and(dirty::text='$2') FROM resident)" 'Unexpected buffer state.'
}
# Set hint bits before writing out the initial heap.
sql 'SELECT * FROM stock'
sample inserted true
previous=$(sql 'SELECT checkpoint_lsn FROM pg_control_checkpoint()')
sql 'CHECKPOINT'
redo=$(sql 'SELECT redo_lsn FROM pg_control_checkpoint()')
sql 'SELECT checkpoint_lsn,redo_lsn FROM pg_control_checkpoint()'
check "(SELECT checkpoint_lsn>'$previous' AND redo_lsn>'$previous' FROM pg_control_checkpoint())" 'Checkpoint did not advance.'
sample checkpointed false
heap="$cluster/$(sql "SELECT pg_relation_filepath('stock')")"
cp "$heap" "$work/baseline"
sql "SELECT pg_buffercache_evict(bufferid) FROM pg_buffercache WHERE $target"
sample evicted absent
scan() {
    plan=$(sql 'EXPLAIN (ANALYZE,BUFFERS,FORMAT JSON) SELECT * FROM stock')
    counts=$(sql "SELECT p->>'Shared Read Blocks',p->>'Shared Hit Blocks'
                  FROM (SELECT (\$\$$plan\$\$::json->0)->'Plan' AS p) s")
    echo "$1 shared_reads|shared_hits $counts"
    [ "$counts" = "$2" ]
}
scan reload '1|0'
sample reloaded false
scan repeat '0|1'
write_stock() {
    lo=$(sql 'SELECT pg_current_wal_insert_lsn()')
    sql "UPDATE stock SET units=units+$step"
    hi=$(sql 'SELECT pg_current_wal_insert_lsn()')
    echo "$1 [$lo,$hi)"
    sql "INSERT INTO spans VALUES ('$1','$lo','$hi')"
    pg_waldump -p "$cluster/pg_wal" -s "$lo" -e "$hi" > "$work/dump"
    cat "$work/dump"
    sql 'SELECT stage,lsn,bytes,image_bytes FROM changes ORDER BY lsn'
    check "NOT EXISTS (WITH actual AS (SELECT stage,lsn,bytes,image_bytes FROM changes),
           expected AS (SELECT stage,start_lsn,record_length,block_fpi_length FROM spans
                        CROSS JOIN LATERAL pg_get_wal_block_info(lo,hi,false)
                        WHERE $target AND resource_manager='Heap' AND record_type='HOT_UPDATE')
           (TABLE actual EXCEPT ALL TABLE expected) UNION ALL (TABLE expected EXCEPT ALL TABLE actual))" \
        'Expected each stock update LSN, record length and image length.'
    check "(SELECT count(*)=1 AND bool_and((image_bytes>0)=$2 AND lsn>='$lo' AND lsn<'$hi')
            FROM changes WHERE stage='$1')" 'Unexpected full-page image pattern.'
    dump_lsn=$(sed -n "s/.*lsn: \([^,]*\), .*desc: HOT_UPDATE .*/\1/p" "$work/dump")
    check "(SELECT lsn='$dump_lsn' FROM changes WHERE stage='$1')" 'WAL tools disagree on LSN.'
    if grep -q 'desc: HOT_UPDATE .* FPW' "$work/dump"; then image=true; else image=false; fi
    [ "$image" = "$2" ]
    sample "$1" true
}
write_stock first true
open_writer "BEGIN; INSERT INTO stock VALUES (-1); SELECT units FROM stock ORDER BY units;"
write_stock second false
total=$((start + 2 * step))
check "(SELECT array_agg(units)=ARRAY[$total] FROM stock)
       AND pg_current_wal_flush_lsn()>='$hi' AND (SELECT redo_lsn='$redo' FROM pg_control_checkpoint())" \
    'Expected committed stock, flushed WAL and the same checkpoint.'
cat "$work/writer.log"
grep -Fxq -- -1 "$work/writer.log"
cmp "$heap" "$work/baseline"
echo "Heap unchanged on disk, flushed through $hi, committed=$total pending=-1"
verify_copy
pg_ctl -D "$cluster" -m immediate -w stop
exec 3>&-
wait "$writer" || true
pg_ctl -D "$cluster" -l "$work/restart" -w start
verify_copy
grep -F "redo starts at $redo" "$work/restart"
grep -F 'redo done at' "$work/restart"
check "NOT pg_is_in_recovery() AND (SELECT array_agg(units)=ARRAY[$total] FROM stock)" \
    'Expected only the committed stock after recovery.'
sql 'TABLE stock'
echo "Verified $release $site wal."
