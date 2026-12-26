#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) rows=20000 ;;
    depot) rows=24000 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "$release $site rows=$rows"
sql "CREATE TABLE tickets(id int,route int,zone int,fee int) WITH (autovacuum_enabled=false);
     CREATE INDEX ON tickets(route);
     CREATE TABLE receipts(id int PRIMARY KEY,paid int);
     INSERT INTO receipts SELECT i,i FROM generate_series(1,$rows) i;
     ANALYZE receipts;
     CREATE TABLE days(id int) PARTITION BY RANGE(id);
     CREATE TABLE early PARTITION OF days FOR VALUES FROM (1) TO (101);
     CREATE TABLE late PARTITION OF days FOR VALUES FROM (101) TO (201);
     INSERT INTO days SELECT generate_series(1,200);
     ANALYZE days;
     CREATE TABLE coin(n int);
     INSERT INTO coin VALUES(1),(2),(3);
     ANALYZE coin;
     CREATE TABLE nodes(trial text,phase text,node jsonb,position int)"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
check() {
    [ "$(sql "SELECT ($1) IS TRUE")" = t ] || {
        echo "$2"
        exit 1
    }
}
# Separate sessions prevent settings and cached plans from leaking between trials.
measure() {
    echo "$trial $phase $1"
    output=$(sql "SET jit=off; SET max_parallel_workers_per_gather=0; SET work_mem='16MB';
                $1; EXPLAIN (ANALYZE,BUFFERS,SETTINGS,FORMAT JSON) $query; $query")
    plan=$(printf '%s\n' "$output" | sed '$d')
    result=$(printf '%s\n' "$output" | tail -1)
    echo "result=$result"
    [ "$result" = "$expected" ]
    sql "CREATE TEMP TABLE observed AS SELECT \$\$$plan\$\$::jsonb->0 AS doc;
         INSERT INTO nodes SELECT '$trial','$phase',item,ordinality
         FROM observed,jsonb_path_query(doc,'strict $.** ? (exists (@.\"Node Type\"))') WITH ORDINALITY AS tree(item,ordinality);
         SELECT doc->'Settings',doc->'JIT',doc->'Planning Time',doc->'Execution Time' FROM observed"
    if [ "$trial" = jit ]; then
        check "(coalesce((\$\$$plan\$\$::jsonb->0->'JIT'->>'Functions')::int,0)>0) = ('$phase'='changed')" 'Unexpected JIT compilation.'
    fi
    echo 'kind|estimate|actual|spill|planned|launched'
    sql "SELECT kind,estimate,actual,spill,planned,launched FROM report
         WHERE trial='$trial' AND phase='$phase'"
    check "NOT EXISTS (WITH a AS (SELECT trial,phase,kind,estimate,actual,spill,planned,launched FROM report),
           b AS (SELECT trial,phase,node->>'Node Type',(node->>'Plan Rows')::numeric,(node->>'Actual Rows')::numeric,
                 coalesce(node->>'Sort Space Type'='Disk',false) OR coalesce((node->>'Hash Batches')::int>1,false),
                 (node->>'Workers Planned')::int,(node->>'Workers Launched')::int FROM nodes)
           (TABLE a EXCEPT ALL TABLE b) UNION ALL (TABLE b EXCEPT ALL TABLE a))" 'Expected each measured node, rows, spills and workers.'
    echo 'relation|alias|method|batches|temp_written|index_condition'
    sql "SELECT node->>'Relation Name',node->>'Alias',node->>'Sort Method',node->>'Hash Batches',
                node->>'Temp Written Blocks',node->>'Index Cond'
         FROM nodes WHERE trial='$trial' AND phase='$phase' ORDER BY position"
    check "(SELECT $2 FROM nodes WHERE trial='$trial' AND phase='$phase')" "Unexpected $trial $phase plan."
}
compare() {
    phase=before
    measure "$1" "$3"
    phase=changed
    measure "$2" "$4"
    phase=restored
    measure "$1" "$3"
}
sum=$((rows * (rows + 1) / 2))
populate() {
    sql "TRUNCATE tickets;
         INSERT INTO tickets SELECT i,r,r,i FROM
         (SELECT i,$1 AS r FROM generate_series(1,$rows) i) s;
         ANALYZE tickets"
}
trial=skew
query='SELECT sum(paid) FROM tickets JOIN receipts USING(id) WHERE route=0'
uniform='i%1000'
skew='CASE WHEN i%10<7 THEN 0 WHEN i%10<9 THEN 1 ELSE 2+(i/10)%998 END'
for phase in before changed restored; do
    if [ "$phase" = changed ]; then
        populate "$skew"
        expected=$(sql "SELECT sum(i) FROM generate_series(1,$rows) i WHERE i%10<7")
        measure '' "bool_or(node->>'Node Type'='Seq Scan' AND node->>'Relation Name'='tickets') AND bool_or(node->>'Node Type'='Hash Join')"
    else
        populate "$uniform"
        expected=$((rows / 1000 * (rows / 1000 + 1) * 500))
        measure '' "bool_or(node->>'Index Name'='tickets_route_idx') AND bool_or(node->>'Node Type'='Nested Loop')"
    fi
done
populate "$skew"
trial=target
query='SELECT count(*) FROM tickets WHERE route=1'
expected=$((rows / 5))
compare 'ALTER TABLE tickets ALTER route SET STATISTICS 1; ANALYZE tickets' \
    'ALTER TABLE tickets ALTER route SET STATISTICS 100; ANALYZE tickets' \
    "bool_or(node->>'Relation Name'='tickets' AND (node->>'Plan Rows')::int<$expected/5)" \
    "bool_or(node->>'Relation Name'='tickets' AND (node->>'Plan Rows')::int=$expected)"
sql 'ALTER TABLE tickets ALTER route SET STATISTICS 100; ANALYZE tickets'
trial=joint
query='SELECT count(*) FROM tickets WHERE route=1 AND zone=1'
compare 'DROP STATISTICS IF EXISTS pairs; ANALYZE tickets' \
    'CREATE STATISTICS pairs(mcv) ON route,zone FROM tickets; ANALYZE tickets' \
    "bool_or(node->>'Relation Name'='tickets' AND (node->>'Plan Rows')::int=$expected/5)" \
    "bool_or(node->>'Relation Name'='tickets' AND (node->>'Plan Rows')::int=$expected)"
trial=prepared
query='EXECUTE charges(0)'
expected=$(sql "SELECT sum(i) FROM generate_series(1,$rows) i WHERE i%10<7")
prepare='PREPARE charges(int) AS SELECT sum(fee) FROM tickets WHERE route=$1'
compare "SET plan_cache_mode=force_custom_plan; $prepare" "SET plan_cache_mode=force_generic_plan; $prepare" \
    "bool_or(node->>'Node Type'='Seq Scan')" "bool_or(node->>'Index Cond' LIKE '%\$1%')"
trial=sort
expected=$sum
query='SELECT sum(fee) FROM (SELECT fee FROM tickets ORDER BY fee DESC) s'
compare "SET work_mem='16MB'" "SET work_mem='64kB'" \
    "bool_or(node->>'Sort Space Type'='Memory')" "bool_or(node->>'Sort Space Type'='Disk' AND (node->>'Temp Written Blocks')::int>0)"
trial=hash
query='SELECT sum(paid) FROM tickets JOIN receipts USING(id)'
compare "SET work_mem='16MB'" "SET work_mem='64kB'" \
    "bool_or(node->>'Hash Batches'='1')" "bool_or((node->>'Hash Batches')::int>1 AND (node->>'Temp Written Blocks')::int>0)"
trial=pruning
query='SELECT count(*) FROM days WHERE id=130'
expected=1
compare 'SET enable_partition_pruning=on' 'SET enable_partition_pruning=off' \
    "bool_or(node->>'Relation Name'='late') AND count(*) FILTER (WHERE node->>'Relation Name'='early')=0" \
    "count(*) FILTER (WHERE node->>'Relation Name' IN ('early','late') AND (node->>'Actual Loops')::int=1)=2"
trial=jit
query='SELECT sum(fee) FROM tickets'
expected=$sum
compare 'SET jit=off; SET jit_above_cost=0' 'SET jit=on; SET jit_above_cost=0' "bool_or(node->>'Node Type'='Seq Scan')" "bool_or(node->>'Node Type'='Seq Scan')"
trial=geqo
query='SELECT sum(a.n+b.n+c.n+d.n+e.n+f.n) FROM coin a,coin b,coin c,coin d,coin e,coin f'
expected=8748
compare 'SET geqo=on; SET geqo_threshold=12; SET geqo_seed=0.4' 'SET geqo=on; SET geqo_threshold=5; SET geqo_seed=0.4' \
    "count(*) FILTER (WHERE node->>'Node Type'='Nested Loop')=5" "count(*) FILTER (WHERE node->>'Node Type'='Nested Loop')=5"
check "(SELECT count(DISTINCT scan_order)=2 AND min(scan_order) FILTER (WHERE phase='before') =
        min(scan_order) FILTER (WHERE phase='restored') FROM
        (SELECT phase,string_agg(node->>'Alias',',' ORDER BY position) AS scan_order
         FROM nodes WHERE trial='geqo' GROUP BY phase) orders)" 'Expected reversible GEQO scan order change.'
trial=parallel
query='SELECT sum(fee) FROM tickets'
expected=$sum
settings='SET max_parallel_workers_per_gather=2; SET min_parallel_table_scan_size=0; SET parallel_setup_cost=0; SET parallel_tuple_cost=0'
compare "$settings; SET max_parallel_workers=2" "$settings; SET max_parallel_workers=0" \
    "bool_or(node->>'Workers Planned'='2' AND node->>'Workers Launched'='2')" \
    "bool_or(node->>'Workers Planned'='2' AND node->>'Workers Launched'='0')"
echo "Verified $release $site planner."
