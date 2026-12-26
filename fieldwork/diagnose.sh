#!/bin/sh
set -eu
export LC_ALL=C
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) seed=43 ;;
    depot) seed=97 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "$release $site seed=$seed"
cat >> "$cluster/postgresql.conf" << 'CONF'
shared_preload_libraries='pg_stat_statements'
track_io_timing=on
max_parallel_workers_per_gather=0
jit=off
shared_buffers='64MB'
CONF
if [ "$lab_major" = 18 ]; then echo 'io_method=sync' >> "$cluster/postgresql.conf"; fi
pg_ctl -D "$cluster" -l "$work/log" -w restart > /dev/null
sql "CREATE EXTENSION pg_stat_statements;
     CREATE TABLE tickets(id int PRIMARY KEY, units int);
     INSERT INTO tickets SELECT i,i%$seed FROM generate_series(1,100000) i;
     CREATE VIEW original AS SELECT id,units FROM tickets;
     CREATE VIEW regressed AS SELECT id+0 AS id,units FROM tickets"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
check() {
    [ "$(sql "SELECT ($1) IS TRUE")" = t ] || {
        echo "$2"
        exit 1
    }
}
equal() {
    check 'NOT EXISTS ((TABLE repaired EXCEPT ALL TABLE original) UNION ALL
                       (TABLE original EXCEPT ALL TABLE repaired))' 'Expected every current ticket and quantity exactly once.'
}
equal
sql "INSERT INTO tickets VALUES (-$seed,NULL),(200000+$seed,-1);
     UPDATE tickets SET units=-$seed WHERE id=7;
     ANALYZE tickets"
equal

# Replay the same ordered keys in one warm session per variant. Reset statement
# counters after priming, then measure only the lookup calls.
for variant in original regressed repaired; do
    lookup="SELECT units FROM $variant WHERE id="
    plan=$(sql "EXPLAIN (ANALYZE,BUFFERS,WAL,FORMAT JSON) $lookup -$seed")
    echo "$variant $plan"
    sql "SELECT format('$lookup%s;',k) FROM
         (SELECT i, CASE i%5 WHEN 0 THEN -$seed WHEN 1 THEN 200000+$seed WHEN 2 THEN 7
                   WHEN 3 THEN i*$seed ELSE 0 END k FROM generate_series(1,50) i) s ORDER BY i" > "$work/keys"
    psql -XAtq -v ON_ERROR_STOP=1 -P null=NULL > "$work/$variant" << SQL
\o /dev/null
\i $work/keys
SELECT pg_stat_statements_reset();
\o
\i $work/keys
SQL
    metrics=$(sql "SELECT calls,rows,shared_blks_hit,shared_blks_read,total_exec_time FROM pg_stat_statements
                   WHERE query LIKE '$lookup%'")
    echo "replay $variant|$metrics"
    echo "$metrics" | awk -F'|' 'NR!=1 || $1!=50 || $2!=40 || $3<=0 || $4!=0 || $5<=0 {exit 1} END {if (NR!=1) exit 1}'
    hits=$(echo "$metrics" | cut -d'|' -f3)
    ms=$(echo "$metrics" | cut -d'|' -f5)
    case "$variant" in
        original) baseline=$hits ;;
        regressed)
            cmp "$work/original" "$work/regressed"
            [ "$hits" -gt "$((baseline * 10))" ]
            slow_ms=$ms
            slow=$hits
            ;;
        repaired)
            cmp "$work/original" "$work/repaired"
            [ "$((hits * 10))" -le "$slow" ] || {
                echo 'Expected at least 90% fewer shared hits.'
                exit 1
            }
            awk -v ms="$ms" -v slow="$slow_ms" 'BEGIN {exit !(ms+0<slow+0)}' || {
                echo 'Expected lower total execution time.'
                exit 1
            }
            ;;
    esac
done

# One row per page. Stop before moving this synthetic heap to the single
# bounded file. Direct writes avoid warming the OS cache with its contents.
sql "CREATE TABLE pages(payload text STORAGE PLAIN) WITH (autovacuum_enabled=false);
     INSERT INTO pages SELECT repeat('x',5000) FROM generate_series(1,6144);
     CREATE TABLE gate(n int); INSERT INTO gate VALUES (0)"
sql "VACUUM (FREEZE) pages"
heap="$cluster/$(sql "SELECT pg_relation_filepath('pages')")"
pg_ctl -D "$cluster" -m fast -w stop > /dev/null
[ "$(wc -c < "$heap")" = 50331648 ]
dd if="$heap" of=/probe.heap bs=1M oflag=direct conv=fsync status=none
rm "$heap"
ln -s /probe.heap "$heap"
pg_ctl -D "$cluster" -l "$work/log" -w start > /dev/null
verify_copy
io() {
    sql "SELECT sum(reads),sum(read_time) FROM pg_stat_io WHERE backend_type='client backend' AND object='relation'"
}
ticks() { awk '{print $14+$15}' "/proc/$pid/stat"; }
bytes() { awk '/^read_bytes:/ {print $2}' "/proc/$pid/io"; }
for phase in cpu disk lock; do
    case "$phase" in
        cpu)
            query="SELECT sum(length(md5((i+$seed)::text))) FROM generate_series(1,800000) i"
            match="wait_event IS NULL"
            ;;
        disk)
            query="SELECT sum((SELECT octet_length(payload) FROM pages
                     WHERE ctid=('('||(i*$seed%6144)||',1)')::tid)) FROM generate_series(1,6144) i"
            match="wait_event_type='IO' AND wait_event='DataFileRead'"
            ;;
        lock)
            open_writer 'BEGIN; UPDATE gate SET n=n+1;'
            query="UPDATE gate SET n=n+1 RETURNING n"
            match="wait_event_type='Lock' AND wait_event='transactionid' AND
                   pg_blocking_pids(pid)=ARRAY[(SELECT pid FROM pg_stat_activity WHERE application_name='writer')]"
            ;;
    esac
    mkfifo "$work/probe"
    PGAPPNAME=probe psql -XAtq -v ON_ERROR_STOP=1 3>&- < "$work/probe" > "$work/out" &
    client=$!
    exec 4> "$work/probe"
    echo "SET work_mem='64MB'; LOAD 'auto_explain'; SET auto_explain.log_analyze=on; SET auto_explain.log_buffers=on;
          SET auto_explain.log_wal=on; SET auto_explain.log_timing=off;
          SET auto_explain.sample_rate=1; SET auto_explain.log_min_duration=0;" >&4
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='probe' AND state='idle')"
    pid=$(sql "SELECT pid FROM pg_stat_activity WHERE application_name='probe'")
    before=$(io)
    start=$(ticks)
    initial=$(bytes)
    echo "/* $phase */ $query;" >&4
    sample=
    for attempt in $(seq 1 100); do
        sample=$(sql "SELECT query_id,coalesce(wait_event_type,'none'),coalesce(wait_event,'none'),pg_blocking_pids(pid)
                      FROM pg_stat_activity WHERE pid=$pid AND state='active' AND $match")
        if [ -n "$sample" ]; then break; fi
    done
    [ -n "$sample" ] || {
        echo "Missed $phase sample."
        exit 1
    }
    echo "$phase pid=$pid query_id|type|event|blockers $sample"
    query_id=${sample%%|*}
    if [ "$phase" = lock ]; then
        awk '/^State:/ {print "lock Linux state",$2; if ($2!="S") exit 1}' "/proc/$pid/status"
        finish_writer 'COMMIT;'
    fi
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE pid=$pid AND state='idle')"
    elapsed=$(($(ticks) - start))
    read_bytes=$(($(bytes) - initial))
    exec 4>&-
    wait "$client"
    rm "$work/probe"
    after=$(io)
    echo "$phase ticks=$elapsed read_bytes=$read_bytes result=$(cat "$work/out")"
    delta=$(echo "$before|$after" | awk -F'|' '{print $3-$1"|"$4-$2}')
    echo "$phase pg_stat_io reads|ms $delta"
    stats=$(sql "SELECT calls,total_exec_time,shared_blks_hit,shared_blks_read,shared_blk_read_time,wal_bytes
                 FROM pg_stat_statements WHERE queryid=$query_id AND toplevel")
    echo "$phase calls|ms|hits|reads|read_ms|wal $stats"
    echo "$stats" | awk -F'|' 'NR!=1 || $1!=1 || $2<=0 {exit 1} END {if (NR!=1) exit 1}'
    grep -A 14 "Query Text: /[*] $phase [*]/" "$work/log"
    case "$phase" in
        cpu) [ "$elapsed" -gt 0 ] && [ "$read_bytes" = 0 ] && [ "$(cat "$work/out")" = 25600000 ] || exit 1 ;;
        disk)
            [ "$read_bytes" -ge 50331648 ] && [ "$(cat "$work/out")" = 30720000 ] || exit 1
            echo "$delta" | awk -F'|' '$1<6144 || $2<=0 {exit 1}'
            echo "$stats" | awk -F'|' '$1!=1 || $4<6144 || $5<=0 {exit 1}'
            ;;
        lock)
            [ "$(cat "$work/out")" = 2 ]
            echo "$stats" | awk -F'|' '$1!=1 || $6<=0 {exit 1}'
            ;;
    esac
done
echo "Verified $release $site diagnose."
