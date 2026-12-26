#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) rows=8000 clients=4 ;;
    depot) rows=10000 clients=6 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
cat >> "$cluster/postgresql.conf" << 'CONF'
shared_buffers = '32MB'
maintenance_work_mem = '8MB'
max_connections = 12
superuser_reserved_connections = 3
work_mem = '64kB'
hash_mem_multiplier = 2
max_parallel_workers_per_gather = 2
CONF
pg_ctl -D "$cluster" -l "$work/log" -w restart > /dev/null
echo "$release $site rows=$rows clients=$clients"
sql "CREATE TABLE runs(label text PRIMARY KEY,ms numeric,temp_bytes bigint,correct boolean,
        shared_kb int,maintenance_kb int,work_kb int,multiplier numeric,workers int,clients int,slots int);
     INSERT INTO runs VALUES
        ('base1',80,200,true,100,10,2,3,1,4,6),
        ('base2',100,100,true,100,10,2,3,1,4,6),
        ('base3',90,150,true,100,10,2,3,1,4,6)"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
check() {
    [ "$(sql "SELECT ($1) IS TRUE")" = t ] || {
        echo "$2"
        exit 1
    }
}
grade() {
    echo 'label|projected_kb|max_ms|max_temp|accept'
    sql "SELECT label,projected_kb,max_ms,max_temp,accept FROM verdict ORDER BY label"
    check "NOT EXISTS (WITH actual AS (SELECT label,projected_kb,max_ms,max_temp,accept FROM verdict),
           limits AS (SELECT 1.25*max(ms) t,1.25*max(temp_bytes) b FROM runs WHERE label IN ('base1','base2','base3')),
           expected AS (SELECT label,m,t,b,correct AND clients<=slots AND m<=65536 AND ms<=t AND temp_bytes<=b
             FROM (SELECT *,shared_kb+2*maintenance_kb+clients*(workers+1)*work_kb*(1+multiplier) m FROM runs) r
             CROSS JOIN limits WHERE label NOT IN ('base1','base2','base3'))
           (TABLE actual EXCEPT ALL TABLE expected) UNION ALL (TABLE expected EXCEPT ALL TABLE actual))" 'Expected the repeat limits, memory projection and independent admission checks.'
}
# Exercise inclusive boundaries and faster failures independently of scheduler noise.
sql "INSERT INTO runs SELECT label,ms,bytes,ok,65536-20-64+extra,10,2,3,1,4,slots
     FROM (VALUES ('edge',125,250,true,0,4),('slow',126,100,true,0,4),
                  ('spill',70,251,true,0,4),('lost',20,50,false,0,4),
                  ('ram',30,50,true,1,4),('pool',40,50,true,0,3)) v(label,ms,bytes,ok,extra,slots)"
grade
sql "TRUNCATE runs;
     CREATE EXTENSION pgstattuple;
     CREATE TABLE stock(id int PRIMARY KEY,rev int,pad text) WITH (autovacuum_enabled=false);
     CREATE INDEX revisions ON stock(rev,id);
     CREATE TABLE samples(label text,round int,rss_kb bigint,connections int);
     CREATE PROCEDURE churn(tag text,n int) LANGUAGE plpgsql AS \$\$
     BEGIN
       FOR j IN 1..n LOOP
         PERFORM id FROM stock ORDER BY pad,id;
         UPDATE stock SET rev=rev+1;
         PERFORM pg_stat_clear_snapshot();
         INSERT INTO samples SELECT tag,j,
            substring(pg_read_file('/proc/self/status',0,8192) FROM 'VmHWM:[[:space:]]+([0-9]+)')::bigint,
            count(*) FROM pg_stat_activity WHERE backend_type='client backend';
         COMMIT;
       END LOOP;
     END \$\$"
for label in base1 base2 base3 replay lost ram pool; do
    rounds=5
    kb=64
    demand=$clients
    case "$label" in
        lost) rounds=1 ;;
        ram) kb=8192 ;;
        pool) demand=10 ;;
    esac
    sql "TRUNCATE stock;
         INSERT INTO stock SELECT i,0,repeat(md5(i::text),5) FROM generate_series(1,$rows) i"
    counters="SELECT temp_bytes,temp_files FROM pg_stat_database WHERE datname=current_database()"
    before=$(sql "$counters")
    # Each CALL runs at top level so the five rounds commit separately.
    PGOPTIONS="-c work_mem=${kb}kB" psql -XAtq -v ON_ERROR_STOP=1 << SQL
SELECT clock_timestamp() AS started \gset
CALL churn('$label',$rounds);
INSERT INTO runs SELECT '$label',extract(epoch FROM clock_timestamp()-:'started'::timestamptz)*1000,0,
  (SELECT count(*)=$rows AND bool_and(id BETWEEN 1 AND $rows AND rev=5) FROM stock),
  pg_size_bytes(current_setting('shared_buffers'))/1024,pg_size_bytes(current_setting('maintenance_work_mem'))/1024,
  pg_size_bytes(current_setting('work_mem'))/1024,current_setting('hash_mem_multiplier')::numeric,
  current_setting('max_parallel_workers_per_gather')::int,$demand,
  current_setting('max_connections')::int-current_setting('superuser_reserved_connections')::int;
SELECT pg_stat_force_next_flush();
SQL
    after=$(sql "$counters")
    bytes=$((${after%|*} - ${before%|*}))
    files=$((${after#*|} - ${before#*|}))
    if [ "$kb" = 64 ]; then [ "$bytes" -gt 0 ] && [ "$files" -gt 0 ] || exit 1; fi
    echo 'label|ms|correct|temp_bytes|files'
    sql "UPDATE runs SET temp_bytes=$bytes WHERE label='$label';
         SELECT label,ms,correct,temp_bytes,$files AS files FROM runs WHERE label='$label'"
done
echo 'label|ms|temp_bytes|correct|shared_kb|maintenance_kb|work_kb|multiplier|workers|clients|slots'
sql 'TABLE runs'
grade
check "NOT EXISTS(SELECT FROM verdict WHERE label IN ('lost','ram','pool') AND accept)" 'Unsafe replay.'
space() {
    sql "SELECT '$1',table_len,dead_tuple_len,free_space,pg_relation_size('revisions'),
         avg_leaf_density,deleted_pages FROM pgstattuple('stock'),pgstatindex('revisions')"
}
echo 'phase|heap_bytes|dead_bytes|free_bytes|index_bytes|leaf_density|deleted_pages'
space churn
check "(SELECT dead_tuple_len+free_space>table_len/2 FROM pgstattuple('stock'))" 'Expected excess heap space.'
PGOPTIONS='-c vacuum_cost_delay=2ms -c vacuum_cost_limit=5' sql 'VACUUM (INDEX_CLEANUP ON, PARALLEL 0) stock' &
vac=$!
progress="FROM pg_stat_progress_vacuum WHERE relid='stock'::regclass"
await_sql "SELECT EXISTS(SELECT $progress AND heap_blks_scanned>0)"
snapshot="SELECT 'vacuum',pid,phase,heap_blks_scanned,heap_blks_total $progress"
sql "$snapshot"
sql "CALL churn('overlap',2)"
check "EXISTS(SELECT $progress)" 'Expected concurrent maintenance.'
sql "$snapshot"
wait "$vac"
echo 'peak|label|rss_kb|connections'
sql "SELECT 'peak',label,max(rss_kb),max(connections) FROM samples GROUP BY label ORDER BY label"
check "(SELECT min(rss_kb)>0 AND count(rss_kb)=count(*) AND max(connections)>=2 FROM samples)" 'Missing peak samples.'
space overlap
sql 'VACUUM (INDEX_CLEANUP ON, PARALLEL 0) stock'
space clean
size=$(sql "SELECT pg_relation_size('revisions')")
sql 'REINDEX INDEX revisions'
space rebuilt
check "(SELECT dead_tuple_len=0 AND free_space>0 FROM pgstattuple('stock')) AND
       pg_relation_size('revisions')<$size AND (SELECT count(*)=$rows AND bool_and(rev=7) FROM stock)" 'Expected cleanup, a smaller index and seven revisions.'
echo "Verified $release $site budget."
