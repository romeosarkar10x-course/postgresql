#!/bin/sh
set -eu
release=$1
lab_major=${release%.*}
export PATH=/opt/course/bin:/usr/bin:/bin LD_LIBRARY_PATH=/opt/course/lib
. /fieldwork/cluster.sh
trap 'status=$?; if [ "$status" != 0 ]; then cat "$work/log" >&2; fi; cleanup' EXIT
[ "$(sql 'SHOW server_version')" = "$release-course" ]
[ "$(sql 'SHOW debug_assertions')" = on ]
echo "shared_preload_libraries = 'lab_wal'" >> "$cluster/postgresql.conf"
pg_ctl -D "$cluster" -l "$work/log" -w restart
verify_copy
psql -Xq -v ON_ERROR_STOP=1 -f /fieldwork/callbacks/setup.sql

# Each plan and result share a session. Only the custom scan session installs a hook.
probe() {
    sql "$1 EXPLAIN (COSTS OFF) $2; $2" > "$work/result" 2> "$work/trace" || {
        cat "$work/trace"
        exit 1
    }
    cat "$work/result" "$work/trace"
    grep -Fq "$3" "$work/result"
    [ "$(tail -1 "$work/result")" = "$4" ]
    [ "$(grep -Fc "$5" "$work/trace" || true)" = "$6" ]
}
rows='SELECT array_agg(id ORDER BY id) FROM'
probe '' "$rows parcel_heap WHERE id>1" 'Seq Scan' '{2,3}' NOTICE 0
probe '' "$rows parcel_feed WHERE id>1" 'Foreign Scan' '{2,3}' 'feed id' 3
probe '' "$rows parcel_trace WHERE id>1" 'Seq Scan' '{2,3}' 'heap slot row' 3
probe '' "$rows parcel_heap TABLESAMPLE system(100)" 'Sample Scan' '{1,2,3}' NOTICE 0
probe '' "$rows parcel_heap TABLESAMPLE lab_sample(100)" 'Sample Scan' '{1,2,3}' 'system block 0' 1
probe '' "$rows parcel_heap TABLESAMPLE lab_sample(0)" 'Sample Scan' '' 'system block end' 1
probe "LOAD 'lab_custom';" "$rows parcel_heap WHERE id>1" 'Custom Scan (ParcelScan)' '{2,3}' 'custom candidate' 3
sql "CREATE INDEX ordinary ON parcel_heap USING gist(box(point(id,id),point(id,id)))"
settings='SET enable_seqscan=off; SET enable_indexonlyscan=off; SET enable_bitmapscan=off;'
match="WHERE box(point(id,id),point(id,id)) && box '(2,2),(2,2)'"
probe "$settings" "$rows parcel_heap $match" 'Index Scan using ordinary' '{2}' NOTICE 0
probe "$settings" "$rows parcel_index $match" 'Index Scan using traced' '{2}' 'gist tid hit' 1

first=$(sql 'SELECT mark(10)')
echo "Flushed parcel 10 at $first"
sql CHECKPOINT
end=$(sql 'SELECT mark(20)')
echo "Flushed parcel 20 at $end"
if grep -q 'replayed parcel' "$work/log"; then exit 1; fi
pg_ctl -D "$cluster" -m immediate -w stop
pg_ctl -D "$cluster" -l "$work/log" -w start
verify_copy
grep 'replayed parcel' "$work/log"
[ "$(sed -n 's/.*replayed parcel //p' "$work/log")" = "20 at $end" ]
[ "$(sql "$rows parcel_index")" = '{1,2,3}' ]
echo "Verified $release callbacks."
