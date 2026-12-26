#!/bin/sh
set -eu
export LC_ALL=C
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) hot=8 seed=420 ;;
    depot) hot=6 seed=911 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "$release $site seed=$seed hot=$hot/10"
sql "CREATE TABLE runs(id int PRIMARY KEY, workload text, cache text, clients int, trial int, tps numeric);
     CREATE TABLE samples(run_id int REFERENCES runs, us bigint, retries int);
     INSERT INTO runs VALUES (1,'write','cold',5,1,80),(2,'write','cold',10,1,100),
                             (3,'read','warm',5,1,250),(4,'write','cold',5,2,100);
     INSERT INTO samples SELECT 1,i*i,i%3 FROM generate_series(102,1,-1) i;
     INSERT INTO samples VALUES (1,NULL,2),(1,NULL,0),(2,500,0),(3,10,0),(4,20,1)"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
compare() {
    [ "$(sql "WITH actual AS ($1), expected AS ($2)
        SELECT NOT EXISTS ((TABLE actual EXCEPT ALL TABLE expected) UNION ALL
                           (TABLE expected EXCEPT ALL TABLE actual))")" = t ] || {
        echo "$3"
        exit 1
    }
}
grade() {
    compare 'SELECT run_id,successes,errors,retries,p50,p95,p99 FROM latency' \
        'SELECT run_id,n,errors,retries,a[ceil(n*.50)],a[ceil(n*.95)],a[ceil(n*.99)]
         FROM (SELECT run_id,count(us) n,count(*)-count(us) errors,sum(retries) retries,
                      array_agg(us ORDER BY us) a FROM samples GROUP BY run_id) s' \
        'Expected counts and nearest-rank latency in microseconds for every run.'
    compare 'SELECT workload,cache,clients FROM saturation' \
        'WITH means AS (SELECT workload,cache,clients,avg(tps) rate FROM runs GROUP BY 1,2,3)
         SELECT workload,cache,min(clients) FROM means m
         WHERE rate >= .9*(SELECT max(rate) FROM means x WHERE (x.workload,x.cache)=(m.workload,m.cache))
         GROUP BY workload,cache' 'Expected first client count reaching 90% of peak mean TPS per workload and cache.'
}
grade
sql "TRUNCATE samples,runs;
     CREATE TABLE orders(id int PRIMARY KEY,merchant int NOT NULL);
     INSERT INTO orders SELECT i,CASE WHEN i%10<$hot THEN 1 ELSE 2+(i/10)%100 END
       FROM generate_series(1,2000000) i;
     CREATE TABLE counters(merchant int,lane int,hits bigint NOT NULL,PRIMARY KEY(merchant,lane));
     INSERT INTO counters SELECT i,j,0 FROM generate_series(1,101) i CROSS JOIN generate_series(0,15) j;
     ANALYZE orders"
distribution=$(sql 'SELECT count(*),count(*) FILTER (WHERE merchant=1),count(DISTINCT merchant) FROM orders')
echo "orders|hot|merchants $distribution"
[ "$distribution" = "2000000|$((hot * 200000))|101" ]
echo 'max_connections=210' >> "$cluster/postgresql.conf"
cat > "$work/read.sql" << 'SQL'
\set key random(1,2000000)
SELECT merchant FROM orders WHERE id=:key;
SQL
cat > "$work/write.sql" << 'SQL'
\set key random(1,2000000)
UPDATE counters SET hits=hits+1 WHERE lane=(:key::int/1000)%16 AND merchant=(SELECT merchant FROM orders WHERE id=:key);
SQL
cat > "$work/mixed.sql" << 'SQL'
\set key random(1,2000000)
BEGIN;
SELECT merchant FROM orders WHERE id=:key \gset
UPDATE counters SET hits=hits+1 WHERE lane=(:key::int/1000)%16 AND merchant=:merchant;
COMMIT;
SQL

bench() {
    pgbench -n -M prepared -c "$clients" -j 2 -t "$1" --random-seed="$2" --max-tries=3 \
        -f "$work/$workload.sql" -l --log-prefix="$work/logs" > "$work/summary"
    # One log per worker. Preserve failed transactions, including their retries.
    awk 'NF!=7 || $3 !~ /^([0-9]+|failed|failed-in-transaction)$/ || $7 !~ /^[0-9]+$/ {exit 1}
         {print $1,$2,$3,$7}' "$work"/logs.* > "$work/transactions"
    rm "$work"/logs.*
    tps=$(awk '/^tps =/ {print $3}' "$work/summary")
    errors=$(awk '/^number of failed transactions:/ {print $5}' "$work/summary")
    retries=$(awk '/^total number of retries:/ {print $5}' "$work/summary")
    valid=$(sql "CREATE TEMP TABLE log(client int, seq int, elapsed text, retries int,PRIMARY KEY(client,seq));
         COPY log FROM '$work/transactions' WITH (DELIMITER ' ');
         INSERT INTO runs VALUES ($id,'$workload','$cache',$clients,$trial,$tps);
         INSERT INTO samples SELECT $id,CASE WHEN elapsed LIKE 'failed%' THEN NULL ELSE elapsed::bigint END,retries FROM log;
         SELECT count(*)=$clients*$1 AND min(client)=0 AND max(client)=$clients-1
           AND min(seq)=1 AND max(seq)=$1 AND count(*) FILTER (WHERE elapsed LIKE 'failed%')=$errors
           AND sum(retries)=$retries FROM log")
    [ "$valid" = t ] || {
        cat "$work/summary"
        echo 'Incomplete log or mismatch with pgbench totals.'
        exit 1
    }
    if [ "$workload" != read ]; then hits=$((hits + clients * $1 - errors)); fi
}
id=0
hits=0
echo 'workload|cache|clients|trial|tps|successes|errors|retries|p50_us|p95_us|p99_us'
for workload in read write mixed; do
    for clients in 5 10 25 50 100 200; do
        for trial in 1 2; do
            pg_ctl -D "$cluster" -l "$work/log" -w restart > /dev/null
            for cache in cold warm; do
                id=$((id + 1))
                if [ "$cache" = warm ]; then
                    bench 8 "$((seed + trial + 10))"
                    sql "DELETE FROM samples WHERE run_id=$id; DELETE FROM runs WHERE id=$id"
                fi
                bench 32 "$((seed + trial))"
                sql "SELECT workload,cache,clients,trial,tps,successes,errors,retries,p50,p95,p99
                     FROM runs JOIN latency ON id=run_id WHERE id=$id"
                [ "$(sql 'SELECT count(*),sum(hits) FROM counters')" = "1616|$hits" ] || {
                    echo 'Counter total disagrees with successful writes.'
                    exit 1
                }
            done
        done
    done
done
grade
echo 'saturation workload|cache|clients'
sql 'SELECT workload,cache,clients FROM saturation ORDER BY 1,2'
echo "Verified $release $site load."
