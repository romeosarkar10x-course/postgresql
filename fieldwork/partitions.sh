#!/bin/sh
# Run through single.sh in a disposable cluster.
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) lo=20 hi=30 codes="1,3" buckets=2 previous=active_loads ;;
    depot) lo=40 hi=55 codes="2,4,7" buckets=3 previous=overflow ;;
    *) exit 2 ;;
esac
expect() {
    actual=$(sql "$2")
    printf '%s %s\n' "$1" "$actual"
    [ "$actual" = "$3" ] || {
        echo "Expected $3" >&2
        exit 1
    }
}
expect release "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql "CREATE TABLE loads(id integer) PARTITION BY RANGE(id);
    CREATE TABLE retired PARTITION OF loads FOR VALUES FROM (0) TO (10);
    CREATE TABLE active_loads PARTITION OF loads FOR VALUES FROM (10) TO (20);
    CREATE TABLE overflow PARTITION OF loads DEFAULT;
    CREATE TABLE incoming (LIKE loads);
    INSERT INTO loads VALUES (1),(9),(12),($lo+1),($hi-2),($hi+5);
    INSERT INTO incoming VALUES ($lo+2)"
identities="SELECT 'loads'::regclass::oid,'retired'::regclass::oid,'incoming'::regclass::oid"
before=$(sql "$identities")
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
expect 'same tables' "$identities" "$before"
expect 'detached archive' "SELECT relispartition,(SELECT array_agg(id ORDER BY id) FROM retired)
    FROM pg_class WHERE oid='retired'::regclass" 'f|{1,9}'
expect 'after cutover' "SELECT tableoid::regclass,array_agg(id ORDER BY id) FROM loads
    GROUP BY tableoid ORDER BY tableoid::regclass::text" "active_loads|{12}
incoming|{$((lo + 1)),$((lo + 2)),$((hi - 2))}
overflow|{$((hi + 5))}"
expect 'strategy, key, default and leaves' "SELECT partrelid::regclass,partstrat,a.attname,a.atttypid::regtype,
    partdefid::regclass,count(*) FROM pg_partitioned_table
    JOIN pg_attribute a ON a.attrelid=partrelid AND a.attnum=partattrs[0]
    JOIN pg_inherits ON inhparent=partrelid
    WHERE partrelid IN ('loads'::regclass,'lanes'::regclass,'bins'::regclass) AND partnatts=1
    GROUP BY partrelid,partstrat,a.attname,a.atttypid,partdefid ORDER BY partrelid::regclass::text" "bins|h|id|integer|-|$buckets
lanes|l|id|integer|other_lane|2
loads|r|id|integer|overflow|3"
expect 'range routes' "WITH routed AS (
        INSERT INTO loads VALUES (1),($lo-1),($lo),($hi-1),($hi),(NULL) RETURNING id,tableoid)
    SELECT coalesce(id::text,'null'),tableoid::regclass FROM routed ORDER BY id" "1|overflow
$((lo - 1))|$previous
$lo|incoming
$((hi - 1))|incoming
$hi|overflow
null|overflow"
expect 'list bound' "SELECT array_agg(code::integer ORDER BY code::integer)
    FROM pg_class, regexp_split_to_table(substring(pg_get_expr(relpartbound,oid) FROM '[(](.*)[)]'),',') code
    WHERE oid='express'::regclass" "{$codes}"
expect 'list routes' "INSERT INTO lanes SELECT generate_series(-1,9) UNION ALL SELECT NULL::integer;
    SELECT tableoid::regclass,array_agg(id ORDER BY id) FROM lanes GROUP BY tableoid
    ORDER BY tableoid::regclass::text" "express|{$codes}
other_lane|$(sql "SELECT array_agg(n ORDER BY n) FROM (SELECT generate_series(-1,9) n UNION ALL SELECT NULL) s
    WHERE n NOT IN ($codes) OR n IS NULL")"
expect 'hash rows, buckets and correct routes' "INSERT INTO bins SELECT generate_series(-40,60);
    SELECT count(*),count(DISTINCT tableoid),bool_and(EXISTS (SELECT FROM generate_series(0,$buckets-1) r
        WHERE tableoid::regclass::text='bin_'||r AND satisfies_hash_partition('bins'::regclass,$buckets,r,id)))
    FROM bins" "101|$buckets|t"
echo 'Sample hash routes'
sql 'SELECT id,tableoid::regclass FROM bins WHERE id BETWEEN 0 AND 9 ORDER BY id'
# Isolate partition pruning from CHECK-based constraint exclusion. Count only executed scans.
for mode in off on; do
    scans='active_loads:0,incoming:1,overflow:0'
    if [ "$mode" = on ]; then scans='incoming:1'; fi
    expect "pruning $mode" "SET constraint_exclusion=off; SET enable_partition_pruning=$mode;
        CREATE TEMP TABLE plans(doc jsonb);
        DO \$\$ DECLARE p jsonb; BEGIN
            EXECUTE 'EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, FORMAT JSON) SELECT id FROM loads WHERE id=$lo' INTO p;
            INSERT INTO plans VALUES(p);
        END \$\$;
        SELECT string_agg((node->>'Relation Name')||':'||(node->>'Actual Rows')::numeric::int,',' ORDER BY node->>'Relation Name')
        FROM plans, jsonb_path_query(doc,'strict $.** ? (exists (@.\"Relation Name\"))') node
        WHERE (node->>'Actual Loops')::int > 0" "$scans"
done
echo "Verified $release $site partitions."
