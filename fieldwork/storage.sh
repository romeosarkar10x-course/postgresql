#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) extra=1 rows=128 width=12000 ;;
    depot) extra=7 rows=192 width=16000 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
awk '$2=="/store" && $3=="tmpfs" {ok=1} END {exit !ok}' /proc/self/mounts
mkdir /store/archive
echo "$release $site extra_pages=$extra receipts=$rows width=$width"
sql "CREATE TABLESPACE archive LOCATION '/store/archive'"
sql "CREATE UNLOGGED TABLE spool(payload text) WITH (autovacuum_enabled=false) TABLESPACE archive;
     ALTER TABLE spool ALTER COLUMN payload SET STORAGE PLAIN;
     CREATE EXTENSION pgstattuple;
     CREATE TABLE receipts(id integer, label text, memo text COMPRESSION pglz, scan text)
       WITH (autovacuum_enabled=false,toast.autovacuum_enabled=false);
     ALTER TABLE receipts ALTER COLUMN scan SET STORAGE EXTERNAL;
     INSERT INTO receipts SELECT n,'parcel',repeat('m',$width),repeat('s',$width)
       FROM generate_series(1,$rows) g(n)"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql

identity="SELECT 'spool'::regclass::oid,pg_relation_filenode('spool')"
before=$(sql "$identity")
sql 'TRUNCATE spool'
after=$(sql "$identity")
echo "before truncate oid|filenode $before"
echo "after truncate oid|filenode $after"
[ "${before%|*}" = "${after%|*}" ] && [ "${before#*|}" != "${after#*|}" ] || exit 1
# Each plain tuple needs a page. A single transaction and no index keep this bounded.
sql "INSERT INTO spool SELECT repeat('x',5000) FROM generate_series(1,131072+$extra)"
sql 'VACUUM spool'
echo 'relation_oid|filenode|tablespace_oid|name|location|path'
sql "SELECT c.oid,pg_relation_filenode(c.oid),s.oid,s.spcname,pg_tablespace_location(s.oid),
            pg_relation_filepath(c.oid) FROM pg_class c JOIN pg_tablespace s ON s.oid=c.reltablespace
     WHERE c.oid='spool'::regclass"
path=$(sql "SELECT pg_relation_filepath('spool')")
[ "$(readlink -f "$cluster/$path")" = "/store/archive/${path#pg_tblspc/*/}" ]
echo 'fork|segment|path|bytes'
for suffix in '' .1 _fsm _vm _init; do
    case "$suffix" in
        '') fork=main segment=0 ;;
        .1) fork=main segment=1 ;;
        *) fork=${suffix#_} segment=0 ;;
    esac
    bytes=$(stat -c %s "$cluster/$path$suffix")
    echo "$fork|$segment|$path$suffix|$bytes"
    case "$suffix" in
        '') [ "$bytes" = 1073741824 ] ;;
        .1) [ "$bytes" = "$((extra * 8192))" ] ;;
        _init) [ "$bytes" = 0 ] ;;
        *) [ "$bytes" -gt 0 ] ;;
    esac
done > "$work/files"
cat "$work/files"
sql 'SELECT fork,segment,path,bytes FROM files ORDER BY fork,segment' > "$work/answer"
LC_ALL=C sort "$work/files" > "$work/expected"
LC_ALL=C sort "$work/answer" > "$work/observed"
cmp "$work/expected" "$work/observed" || {
    echo 'Expected all physical files with individual lengths.'
    exit 1
}
sql 'DROP VIEW files; DROP TABLE spool'
sql 'DROP TABLESPACE archive'

toast=$(sql "SELECT reltoastrelid::regclass FROM pg_class WHERE oid='receipts'::regclass")
receipt_path=$(sql "SELECT pg_relation_filepath('receipts')")
[ -f "$cluster/$receipt_path" ] && [ ! -e "$cluster/${receipt_path}_init" ] || exit 1
echo "Logged receipts has no ${receipt_path}_init"
echo 'heap_path|toast|toast_path'
sql "SELECT pg_relation_filepath('receipts'), '$toast', pg_relation_filepath('$toast')"
sample() {
    echo "$1 field|logical|stored|compression"
    sql "SELECT field,logical,stored,compression FROM sizes ORDER BY field"
    [ "$(sql "WITH expected AS (
                  SELECT 'label',octet_length(label),pg_column_size(label),pg_column_compression(label) FROM receipts WHERE id=1
                  UNION ALL SELECT 'memo',octet_length(memo),pg_column_size(memo),pg_column_compression(memo) FROM receipts WHERE id=1
                  UNION ALL SELECT 'scan',octet_length(scan),pg_column_size(scan),pg_column_compression(scan) FROM receipts WHERE id=1
              ), observed AS (SELECT field,logical,stored,compression FROM sizes)
              SELECT NOT EXISTS ((TABLE expected EXCEPT ALL TABLE observed)
                       UNION ALL (TABLE observed EXCEPT ALL TABLE expected))")" = t ] || {
        echo 'Expected current stored and logical sizes and compression.'
        exit 1
    }
    echo "$1 heap|toast_heap|total|live_chunks|dead_chunks|free_bytes"
    stats=$(sql "SELECT pg_relation_size('receipts'),pg_relation_size('$toast'),pg_total_relation_size('receipts'),
                tuple_count,dead_tuple_count,free_space FROM pgstattuple('$toast')")
    echo "$stats"
    IFS='|' read -r heap overflow total live dead free << STATS
$stats
STATS
    case "$1" in
        baseline) [ "$dead" = 0 ] ;;
        replaced)
            [ "$heap" -gt "$previous_heap" ]
            [ "$overflow" -gt "$previous_size" ] && [ "$total" -gt "$previous_total" ] || exit 1
            [ "$dead" = "$previous_live" ]
            ;;
        vacuumed)
            [ "$overflow" = "$previous_size" ] && [ "$live" = "$previous_live" ] || exit 1
            [ "$dead" = 0 ] && [ "$free" -gt "$previous_free" ] || exit 1
            ;;
    esac
    previous_heap=$heap previous_size=$overflow previous_total=$total previous_live=$live previous_free=$free
    [ "$(sql "SELECT count(*)=$rows AND bool_and(pg_column_size(label)=7 AND pg_column_compression(label) IS NULL
              AND memo=repeat('m',$width) AND pg_column_compression(memo)='pglz' AND pg_column_size(memo)<1000
              AND scan=repeat('$2',$3) AND pg_column_compression(scan) IS NULL AND pg_column_size(scan)=$3)
              FROM receipts")" = t ]
    # Account for every live external value and every chunk byte.
    [ "$(sql "SELECT count(*)=$rows AND bool_and(bytes=$3)
                FROM (SELECT sum(octet_length(chunk_data)) AS bytes FROM $toast GROUP BY chunk_id) chunks")" = t ]
}
sql 'VACUUM receipts'
sample baseline s "$width"
sql "UPDATE receipts SET scan=repeat('z',$width*2)"
sample replaced z "$((width * 2))"
sql 'VACUUM (TRUNCATE FALSE) receipts'
sample vacuumed z "$((width * 2))"
echo "Verified $release $site storage."
