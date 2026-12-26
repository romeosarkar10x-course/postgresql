#!/bin/sh
set -eu
release=$1
fault=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
cd "$work"
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
[ "$(sql 'SHOW block_size')" = 8192 ]
stop() {
    pg_ctl -D data -m fast -w stop > /dev/null
    [ ! -e data/postmaster.pid ]
}
start() {
    pg_ctl -D data -l log -w start > /dev/null
    verify_copy
}
case "$release" in
    17.12)
        n=100
        stop
        pg_checksums --enable -D data
        start
        ;;
    18.7) n=157 ;;
esac
[ "$(sql 'SHOW data_checksums')" = on ]
sql "CREATE EXTENSION amcheck;
     CREATE TABLE receipts(id int PRIMARY KEY, cents int NOT NULL CHECK(cents>0));
     INSERT INTO receipts SELECT i,i*10 FROM generate_series(1,$n) i;
     CREATE ROLE planner LOGIN;
     GRANT CREATE ON SCHEMA public TO planner"
sql 'VACUUM FREEZE receipts'
heap=$(sql "SELECT pg_relation_filepath('receipts')")
index=$(sql "SELECT pg_relation_filepath('receipts_pkey')")
echo "heap=$heap index=$index"
heap_check="SELECT count(*) FROM verify_heapam('receipts')"
index_check="SELECT bt_index_parent_check('receipts_pkey',false,true)"
audit() {
    [ "$(sql "$heap_check")" = 0 ]
    sql "SELECT bt_index_parent_check('receipts_pkey',true,true)"
    pg_amcheck -d postgres -t public.receipts --parent-check --heapallindexed --rootdescend
    [ "$(sql "WITH expected AS (SELECT i,i*10 FROM generate_series(1,$n) i)
        SELECT NOT EXISTS((TABLE expected EXCEPT ALL TABLE receipts)
          UNION ALL (TABLE receipts EXCEPT ALL TABLE expected))")" = t ]
    echo "$1 amcheck=clean pg_amcheck=clean exact_receipts=$n"
}
audit baseline
stop
pg_checksums --check -D data
# Preserve the complete cold backup. Only a new independent copy may receive a fault.
mv data backup
cp -a backup data
# On these 8 KiB amd64 pages, receipt 1 occupies the last 32 bytes of heap
# block 0. Its 16-byte index tuple precedes the 16-byte B-tree special area.
# Check the original amount or key at the expected offset before writing.
case "$fault" in
    heap)
        path=$heap
        block=0
        offset=8188
        original=10
        ;;
    index)
        path=$index
        block=1
        offset=16360
        original=1
        ;;
    *) exit 2 ;;
esac
echo "$path" | grep -Eq '^base/[0-9]+/[0-9]+$'
file="$cluster/$path"
[ "$(realpath "$file")" = "$file" ]
[ -f "$file" ] && [ "$(stat -c %h "$file")" = 1 ] || exit 1
[ ! -e data/postmaster.pid ]
pg_checksums --check -D data
[ "$(od -An -tu4 -N4 -j "$offset" "$file" | tr -d ' ')" = "$original" ]
printf '\377' | dd of="$file" bs=1 seek="$offset" count=1 conv=notrunc status=none
if pg_checksums --check -D data > offline 2>&1; then exit 1; fi
cat offline
tr -d '"' < offline | grep -Fq "data/$path, block $block:"
grep -Eq 'Bad checksums: +1$' offline
start
# Isolate each relation. Heap coverage during the index probe would read both.
probe() {
    tool=$1
    name=$2
    shift 2
    if "$@" > result 2>&1; then
        [ "$fault" != "$name" ]
        if [ "$tool/$name" = amcheck/heap ]; then [ "$(cat result)" = 0 ]; fi
        failed=false
    else
        cat result
        [ "$fault" = "$name" ]
        tr -d '"' < result | grep -Fq "invalid page in block $block of relation $path"
        failed=true
    fi
    echo "$tool $name failed=$failed"
}
probe amcheck heap sql "$heap_check"
bad_heap=$failed
probe amcheck index sql "$index_check"
bad_index=$failed
probe pg_amcheck heap pg_amcheck -d postgres -t public.receipts --no-dependent-indexes
probe pg_amcheck index pg_amcheck -d postgres -i public.receipts_pkey --parent-check --rootdescend

sql "CREATE TABLE evidence(heap_failed boolean, index_failed boolean);
     INSERT INTO evidence VALUES ($bad_heap,$bad_index);
     GRANT SELECT ON evidence TO planner"
PGUSER=planner psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
decision=$(PGUSER=planner sql 'SELECT min(action) FROM decision HAVING count(*)=1')
case "$fault/$decision" in
    index/rebuild)
        sql 'REINDEX INDEX receipts_pkey'
        [ "$(sql "SELECT pg_relation_filepath('receipts_pkey')")" != "$index" ]
        [ "$(sql "SELECT pg_relation_filepath('receipts')")" = "$heap" ]
        ;;
    heap/restore)
        stop
        mv data damaged
        pg_checksums --check -D backup
        cp -a backup data
        start
        ;;
    *)
        echo 'Incorrect repair decision.' >&2
        exit 1
        ;;
esac
audit repaired
stop
pg_checksums --check -D data
pg_checksums --check -D backup
echo "Verified $release $fault repair=$decision."
