#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) rows=3 ;;
    depot) rows=8 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "$release $site rows=$rows"
sql "CREATE EXTENSION pageinspect;
     CREATE EXTENSION pg_visibility;
     CREATE TABLE parcels(id integer PRIMARY KEY, note text) WITH (autovacuum_enabled=false);
     INSERT INTO parcels SELECT i,'ready' FROM generate_series(1,$rows) g(i)"
sql 'VACUUM parcels'
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql

# Keep the raw page independent of the reader's MVCC snapshot.
sql "CREATE VIEW physical AS
     SELECT p.*,f.raw_flags,f.combined_flags
     FROM heap_page_items(get_raw_page('parcels',0)) p
     LEFT JOIN LATERAL heap_tuple_infomask_flags(t_infomask,t_infomask2) f ON true;
     CREATE FUNCTION probe() RETURNS jsonb LANGUAGE plpgsql AS \$\$
     DECLARE result jsonb;
     BEGIN
       SET LOCAL enable_seqscan=off;
       SET LOCAL enable_bitmapscan=off;
       EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON, TIMING OFF) SELECT id FROM parcels ORDER BY id' INTO result;
       RETURN result->0->'Plan';
     END \$\$"
check() {
    [ "$(sql "SELECT ($1) IS TRUE")" = t ] || {
        echo "$2"
        exit 1
    }
}
sample() {
    echo "$1 lower|upper|special|pagesize"
    sql "SELECT lower,upper,special,pagesize FROM page_header(get_raw_page('parcels',0))"
    check "pg_relation_size('parcels')=current_setting('block_size')::int AND
           (SELECT lower=24+4*count(*) AND lower<upper AND upper<=special AND special=pagesize
            FROM page_header(get_raw_page('parcels',0)),physical GROUP BY lower,upper,special,pagesize)" 'Unexpected page layout.'
    echo "$1 lp|state|offset|length|xmin|xmax|link|flags|combined"
    sql 'SELECT lp,lp_flags,lp_off,lp_len,t_xmin,t_xmax,t_ctid,raw_flags,combined_flags FROM physical ORDER BY lp'
    check "NOT EXISTS (WITH actual AS (SELECT lp,state,offset_or_target,bytes,creator,updater,link FROM slots),
                    expected AS (SELECT lp,lp_flags,lp_off,lp_len,t_xmin,t_xmax,t_ctid FROM physical)
                    (TABLE expected EXCEPT ALL TABLE actual) UNION ALL (TABLE actual EXCEPT ALL TABLE expected))" \
        'Expected every line pointer and its current raw header.'
    check "(SELECT count(*)=1 AND bool_and(visible=$2 AND frozen=$3) FROM bits) AND
           (SELECT all_visible=$2 AND all_frozen=$3 FROM pg_visibility_map('parcels',0))" \
        'Expected current all-visible and all-frozen bits.'
    plan=$(sql "SELECT p->>'Node Type',p->>'Index Name',(p->>'Actual Rows')::numeric::integer,p->>'Heap Fetches' FROM probe() p")
    echo "$1 visible=$2 frozen=$3 plan|index|rows|heap_fetches $plan"
    [ "${plan%|*}" = "Index Only Scan|parcels_pkey|$rows" ]
    if [ "$2" = true ]; then
        [ "${plan##*|}" = 0 ]
    else
        [ "${plan##*|}" -gt 0 ]
    fi
}
visible='SELECT id,note,ctid,xmin,xmax FROM parcels ORDER BY id'
original=$(sql 'SELECT DISTINCT xmin FROM parcels')
sample baseline true false
open_writer "BEGIN ISOLATION LEVEL REPEATABLE READ; $visible;"
hot=$((rows + 1))
cold=$((rows + 2))
aborted=$((rows + 3))
first=$(sql "UPDATE parcels SET note='sent' WHERE id=1 RETURNING xmin")
second=$(sql "UPDATE parcels SET id=20 WHERE id=2 RETURNING xmin")
third=$(sql "BEGIN; UPDATE parcels SET note='lost' WHERE id=3 RETURNING xmin; ROLLBACK")
echo "insert=$original HOT=$first indexed=$second rollback=$third"
echo 'fresh id|note|ctid|xmin|xmax'
sql "$visible" > "$work/current"
cat "$work/current"
check "(SELECT count(*)=$rows AND bool_and(CASE id
         WHEN 1 THEN note='sent' AND ctid='(0,$hot)' AND xmin='$first'
         WHEN 20 THEN note='ready' AND ctid='(0,$cold)' AND xmin='$second'
         ELSE id BETWEEN 3 AND $rows AND note='ready' AND xmin='$original' AND ctid=('(0,'||id||')')::tid
         END) FROM parcels)" 'Fresh snapshot mismatch.'
sample changed false false
check "(SELECT count(*)=$aborted AND bool_and(lp_flags=1 AND lp_len>0 AND CASE lp
         WHEN 1 THEN t_xmin='$original' AND t_xmax='$first' AND t_ctid='(0,$hot)' AND 'HEAP_HOT_UPDATED'=ANY(raw_flags)
         WHEN 2 THEN t_xmin='$original' AND t_xmax='$second' AND t_ctid='(0,$cold)' AND NOT 'HEAP_HOT_UPDATED'=ANY(raw_flags)
         WHEN 3 THEN t_xmax='$third' AND t_ctid='(0,$aborted)' AND 'HEAP_XMAX_INVALID'=ANY(raw_flags)
         WHEN $hot THEN t_xmin='$first' AND 'HEAP_ONLY_TUPLE'=ANY(raw_flags)
         WHEN $cold THEN t_xmin='$second' AND NOT 'HEAP_ONLY_TUPLE'=ANY(raw_flags)
         WHEN $aborted THEN t_xmin='$third' AND pg_xact_status(t_xmin::text::xid8)='aborted'
         ELSE t_xmin='$original' END) FROM physical)" 'Unexpected update chains or rollback.'
sql 'VACUUM (INDEX_CLEANUP ON) parcels'
sample retained false false
check "(SELECT count(*)=$cold AND bool_and(t_xmin<>'$third') FROM physical WHERE lp_flags=1)" 'Expected removal of the aborted version.'
check "(SELECT count(*)=2 FROM physical WHERE lp IN (1,2) AND lp_flags=1 AND t_xmin='$original')" 'Lost retained versions.'
finish_writer "$visible; COMMIT;"
echo 'retained before and after id|note|ctid|xmin|xmax'
cat "$work/writer.log"
# System xmax reflects the physical update even in the old snapshot.
sql "SELECT i,'ready',('(0,'||i||')')::tid,'$original',
            CASE WHEN pass=1 THEN 0 WHEN i=1 THEN $first WHEN i=2 THEN $second WHEN i=3 THEN $third ELSE 0 END
       FROM generate_series(1,2) p(pass) CROSS JOIN generate_series(1,$rows) g(i)
       ORDER BY pass,i" > "$work/expected"
cmp "$work/expected" "$work/writer.log"
sql 'VACUUM (INDEX_CLEANUP ON) parcels'
sample pruned true false
check "(SELECT count(*)=$rows AND bool_and(t_xmin<>'$third') FROM physical WHERE lp_flags=1)
       AND (SELECT lp_flags=2 AND lp_off=$hot AND lp_len=0 FROM physical WHERE lp=1)
       AND (SELECT lp_flags=0 FROM physical WHERE lp=2)" 'Expected HOT redirect and reclaimed indexed slot.'
sql 'VACUUM (FREEZE) parcels'
sample frozen true true
check "(SELECT count(*)=$rows AND bool_and('HEAP_XMIN_FROZEN'=ANY(combined_flags)) FROM physical WHERE lp_flags=1)" 'Missing frozen headers.'
sql "$visible" > "$work/final"
echo 'final id|note|ctid|xmin|xmax'
cat "$work/final"
# Freezing can clear the aborted xmax. Compare the visible versions separately.
cut -d '|' -f1-4 "$work/current" > "$work/before"
cut -d '|' -f1-4 "$work/final" > "$work/after"
cmp "$work/before" "$work/after"
echo "Verified $release $site heap."
