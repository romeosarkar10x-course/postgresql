#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) workers=2 rows=30000 ;;
    depot) workers=3 rows=50000 ;;
    *) exit 2 ;;
esac
cat >> "$cluster/postgresql.conf" << 'CONF'
log_line_prefix = '[%p] '
log_connections = on
log_disconnections = on
log_checkpoints = on
log_autovacuum_min_duration = 0
autovacuum_naptime = '1s'
CONF
pg_ctl -D "$cluster" -l "$work/log" -m fast -w restart > /dev/null
verify_copy
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "$release $site rows=$rows workers=$workers"
sql "CREATE TABLE receipts WITH (parallel_workers=$workers,autovacuum_enabled=false) AS
     SELECT n AS id FROM generate_series(1,$rows) AS g(n);
     ANALYZE receipts;
     CREATE VIEW unpaid AS SELECT id FROM receipts WHERE id <= $rows/2;
     CREATE FUNCTION gate(integer) RETURNS integer LANGUAGE plpgsql PARALLEL SAFE AS
     'BEGIN PERFORM pg_advisory_xact_lock_shared(42); RETURN \$1; END';"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
open_writer 'BEGIN; SELECT pg_advisory_xact_lock(42);'
PGAPPNAME=dispatch psql -XAtq -v ON_ERROR_STOP=1 > "$work/result" 3>&- << SQL &
LOAD 'auto_explain';
SET auto_explain.log_min_duration=0;
SET auto_explain.log_analyze=on;
SET auto_explain.log_timing=off;
SET max_parallel_workers_per_gather=$workers;
SET min_parallel_table_scan_size=0;
SET parallel_setup_cost=0;
SET parallel_tuple_cost=0;
SET parallel_leader_participation=off;
SET debug_print_plan=on;
SET debug_print_rewritten=on;
SET debug_print_parse=on;
SELECT sum(gate(id)) FROM unpaid;
SQL
client=$!
await_sql "SELECT count(*)=$workers FROM pg_stat_activity w JOIN pg_stat_activity l ON l.pid=w.leader_pid
    WHERE l.application_name='dispatch' AND l.state='active' AND w.backend_type='parallel worker'
    AND w.wait_event_type='Lock' AND w.wait_event='advisory'"
leader=$(sql "SELECT pid FROM pg_stat_activity WHERE application_name='dispatch' AND backend_type='client backend'")
echo "leader $leader"

# Wait events can change between reads even in one transaction. Retry the
# entire multiset comparison and keep only a matching sample.
sample() {
    echo "$1 pid|owner_pid|role|state|category|event"
    for attempt in 1 2 3; do
        sql "BEGIN;
             CREATE TEMP TABLE observed AS SELECT pid,owner_pid,role,state,category,event FROM roster;
             CREATE TEMP TABLE expected AS
             SELECT pid, CASE WHEN backend_type='parallel worker' THEN leader_pid ELSE pid END AS owner_pid,
                    backend_type,state,wait_event_type,wait_event
             FROM pg_stat_activity
             WHERE backend_type IN ('parallel worker','checkpointer','walwriter','background writer',
                                    'autovacuum launcher','autovacuum worker')
                OR (backend_type='client backend' AND application_name='dispatch');
             SELECT * FROM observed ORDER BY pid;
             SELECT 'difference' FROM ((TABLE observed EXCEPT ALL TABLE expected)
                                 UNION ALL (TABLE expected EXCEPT ALL TABLE observed)) d LIMIT 1;
             COMMIT" > "$work/sample"
        if ! grep -qx difference "$work/sample"; then
            cat "$work/sample"
            return
        fi
    done
    cat "$work/sample"
    echo 'Expected the live roster including owners and waits.' >&2
    exit 1
}
os() {
    pid=$1
    title=$(tr '\000' ' ' < "/proc/$pid/cmdline")
    state=$(awk '/^State:/ {print $2}' "/proc/$pid/status")
    echo "OS $pid $state $title"
    echo "$title" | grep -Fq "postgres: $2"
}
sample blocked
[ "$(grep -Fc "|$leader|parallel worker|active|Lock|advisory" "$work/sample")" = "$workers" ]
while IFS='|' read -r pid owner role rest; do
    case "$role" in
        'client backend') os "$pid" postgres ;;
        'parallel worker') os "$pid" "parallel worker for PID $leader" ;;
        'autovacuum worker') continue ;;
        *) os "$pid" "$role" ;;
    esac
done < "$work/sample"
checkpointer=$(awk -F'|' '$3=="checkpointer" {print $1}' "$work/sample")
finish_writer 'COMMIT;'
wait "$client"
total=$(cat "$work/result")
echo "sum $total"
[ "$total" = "$((rows / 2 * (rows / 2 + 1) / 2))" ]
await_sql "SELECT NOT EXISTS(SELECT FROM pg_stat_activity WHERE pid=$leader OR leader_pid=$leader)"
sample disconnected

# Keep only this connection's records and their continuation lines.
awk -v prefix="[$leader]" '/^\[/ {keep=($1==prefix)} keep' "$work/log" > "$work/trace"
grep -E 'connection authorized|parse tree:|aliasname (unpaid|receipts)|plan:|\{GATHER|Query Text|Aggregate|Gather|Workers|Parallel Seq Scan|Filter:|disconnection:' "$work/trace"
awk -v workers="$workers" '
    /connection authorized: .*application_name=dispatch/ {stage=1}
    stage==1 && /LOG:  parse tree:/ {stage=2}
    stage==2 && /:aliasname unpaid/ {stage=3}
    stage==3 && /LOG:  rewritten parse tree:/ {stage=4}
    stage==4 && /:aliasname receipts/ {stage=5}
    stage==5 && /LOG:  plan:/ {stage=6}
    stage==6 && /\{GATHER/ {stage=7}
    stage==7 && /LOG:  duration: .*plan:/ {stage=8}
    stage==8 && /Query Text: SELECT sum\(gate\(id\)\) FROM unpaid;/ {stage=9}
    stage==9 && /Workers Launched:/ && $NF==workers {stage=10}
    stage==10 && /Parallel Seq Scan on receipts .*actual rows=/ {stage=11}
    stage==11 && /LOG:  disconnection:/ {stage=12}
    END {if (stage!=12) {print "Incomplete query trace at stage",stage; exit 1}}
' "$work/trace"

# Enable a slow vacuum after the query so progress and the log can be matched by PID.
before=$(sql 'SELECT pg_current_wal_lsn()')
sql "ALTER TABLE receipts SET (autovacuum_enabled=true,autovacuum_vacuum_scale_factor=0,
     autovacuum_vacuum_threshold=1,autovacuum_vacuum_cost_delay=10,autovacuum_vacuum_cost_limit=2);
     DELETE FROM receipts WHERE id%2=0"
vacuum="SELECT pid FROM pg_stat_progress_vacuum WHERE datname=current_database() AND relid='receipts'::regclass"
await_sql "SELECT EXISTS($vacuum)"
worker=$(sql "$vacuum")
sql "SELECT 'vacuum progress',pid,relid::regclass,phase,heap_blks_scanned,heap_blks_total
     FROM pg_stat_progress_vacuum WHERE pid=$worker AND relid='receipts'::regclass" > "$work/progress"
grep -F "vacuum progress|$worker|receipts|" "$work/progress"
sample maintenance
[ "$(sql "$vacuum")" = "$worker" ]
grep -Eq "^$worker[|]$worker[|]autovacuum worker[|]active" "$work/sample"
os "$worker" 'autovacuum worker'
await_sql "SELECT autovacuum_count>0 FROM pg_stat_user_tables WHERE relname='receipts'"
grep -E "^\\[$worker\\] LOG:  automatic .*vacuum of table .*public.receipts" "$work/log"
after=$(sql 'SELECT pg_current_wal_flush_lsn()')
echo "WAL $before -> $after"
[ "$(sql "SELECT '$after'::pg_lsn > '$before'::pg_lsn")" = t ]
offset=$(wc -l < "$work/log")
sql CHECKPOINT
tail -n "+$((offset + 1))" "$work/log" | grep -F "[$checkpointer] LOG:  checkpoint complete:"
echo "Verified $release $site processes."
