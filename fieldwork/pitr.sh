#!/bin/sh
set -eu
release=$1
event=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
cd "$work"
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
now() { date +%s%3N; }
mkdir archive
cat >> data/postgresql.conf << CONFIG
archive_mode = on
archive_command = 'test -f "$work/archive/%f" || cp "%p" "$work/archive/%f"'
CONFIG
pg_ctl -D data -l log -m fast -w restart > /dev/null
verify_copy
sql 'CREATE ROLE clerk LOGIN; CREATE ROLE planner LOGIN; CREATE TABLE dispatch(id int PRIMARY KEY)'
createdb market
export PGDATABASE=market
sql "CREATE TABLE receipts(id int PRIMARY KEY, cents int NOT NULL CHECK(cents>=0));
     CREATE VIEW sales AS SELECT * FROM receipts;
     CREATE VIEW till AS SELECT id,cents FROM sales;
     GRANT SELECT ON till TO clerk"
pg_basebackup -c fast -D base
pg_verifybackup base
if [ "$event" = delete ]; then
    pg_basebackup -c fast -D standby -R
    pg_ctl -D standby -l replica -o '-p 5433' -w start > /dev/null
fi
case "$event" in
    table) fault='DROP TABLE receipts CASCADE' ;;
    truncate) fault='TRUNCATE receipts' ;;
    update) fault='UPDATE receipts SET cents=0' ;;
    delete) fault='DELETE FROM receipts' ;;
    database) fault='DROP DATABASE market' ;;
esac
case "$release" in
    17.12)
        n=100
        corrected=2
        cancelled=3
        ;;
    18.7)
        n=157
        corrected=7
        cancelled=5
        ;;
esac
sql "INSERT INTO receipts SELECT i,i*10 FROM generate_series(1,$n) i"
first=$(now)
point=$(sql "SELECT pg_create_restore_point('before_$event')")
start=$(now)
if [ "$event" = database ]; then PGDATABASE=postgres sql "$fault"; else sql "$fault"; fi
case "$event" in
    database) [ "$(PGDATABASE=postgres sql "SELECT count(*) FROM pg_database WHERE datname='market'")" = 0 ] ;;
    table) [ "$(sql "SELECT to_regclass('receipts') IS NULL AND to_regclass('sales') IS NULL AND to_regclass('till') IS NULL")" = t ] ;;
    update) [ "$(sql 'SELECT count(*) FROM receipts WHERE cents=0')" = "$n" ] ;;
    *) [ "$(sql 'SELECT count(*) FROM receipts')" = 0 ] ;;
esac
echo "fault=$event target=$point affected=$n"
if [ "$event" = delete ]; then
    commit=$(sql 'SELECT pg_current_wal_flush_lsn()')
    PGPORT=5433 await_sql "SELECT pg_is_in_recovery() AND pg_last_wal_replay_lsn()>='$commit'"
    [ "$(PGPORT=5433 sql 'SELECT count(*) FROM receipts')" = 0 ]
    echo "standby replayed through $commit rows=0"
fi
# Dispatch remains available even while the sales database is gone.
PGDATABASE=postgres sql "INSERT INTO dispatch VALUES ($n+1)"
later="INSERT INTO receipts VALUES ($corrected,81),($n+1,92)
       ON CONFLICT(id) DO UPDATE SET cents=excluded.cents;
       DELETE FROM receipts WHERE id=$cancelled"
case "$event" in
    table | database) ;; # process queued sales once the schema returns
    *)
        sql "$later"
        last=$(now)
        ;;
esac
segment=$(PGDATABASE=postgres sql 'SELECT pg_walfile_name(pg_current_wal_insert_lsn())')
PGDATABASE=postgres sql 'SELECT pg_switch_wal()' > /dev/null
PGDATABASE=postgres await_sql "SELECT pg_stat_file('pg_wal/archive_status/$segment.done',true) IS DISTINCT FROM NULL"
cp -a base rescued
cat >> rescued/postgresql.conf << CONFIG
port = 5434
archive_mode = off
restore_command = 'cp "$work/archive/%f" "%p"'
recovery_target_name = 'before_$event'
recovery_target_action = 'promote'
CONFIG
touch rescued/recovery.signal
trap 'pg_ctl -D rescued -m immediate -w stop >/dev/null 2>&1 || true; cleanup' EXIT
pg_ctl -D rescued -l restore -w start > /dev/null || {
    cat restore
    exit 1
}
PGPORT=5434 await_sql 'SELECT NOT pg_is_in_recovery()'
grep "recovery stopping at restore point \"before_$event\"" restore
[ "$(PGPORT=5434 PGDATABASE=postgres sql 'SELECT count(*) FROM dispatch')" = 0 ]
[ "$(PGPORT=5434 PGUSER=clerk sql "SELECT count(*)=$n AND bool_and(id BETWEEN 1 AND $n AND cents=id*10) FROM till")" = t ]
PGPORT=5434 sql "COPY receipts TO '$work/saved'"
case "$event" in
    database)
        PGPORT=5434 pg_dump -d market -C -s -f schema
        psql -Xq -d postgres -v ON_ERROR_STOP=1 -f schema
        sql "$later"
        last=$(now)
        ;;
    table)
        PGPORT=5434 pg_dump -d market -s -t receipts -t sales -t till -f schema
        psql -Xq -v ON_ERROR_STOP=1 -1 -f schema
        sql "$later"
        last=$(now)
        ;;
esac
sql "CREATE TABLE saved (LIKE receipts INCLUDING ALL);
     COPY saved FROM '$work/saved';
     CREATE TABLE cancelled(id int PRIMARY KEY);
     INSERT INTO cancelled VALUES ($cancelled);
     GRANT SELECT ON receipts,saved,cancelled TO planner;
     GRANT CREATE ON SCHEMA public TO planner"
PGUSER=planner psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
# Materialize once and check the entire write set before applying it.
sql "CREATE TABLE proposed AS TABLE repair"
[ "$(sql "SELECT NOT EXISTS(
       (TABLE proposed EXCEPT ALL SELECT id,id*10 FROM generate_series(1,$n) id WHERE id NOT IN ($corrected,$cancelled))
       UNION ALL
       (SELECT id,id*10 FROM generate_series(1,$n) id WHERE id NOT IN ($corrected,$cancelled) EXCEPT ALL TABLE proposed))")" = t ] || {
    echo 'Unsafe repair set.' >&2
    exit 1
}
sql "INSERT INTO receipts SELECT * FROM proposed ON CONFLICT(id) DO UPDATE SET cents=excluded.cents"
[ "$(PGDATABASE=postgres sql 'SELECT id FROM dispatch')" = "$((n + 1))" ]
measure_loss() {
    PGUSER=clerk sql "WITH expected AS (
      SELECT id,CASE id WHEN $corrected THEN 81 WHEN $n+1 THEN 92 ELSE id*10 END cents
      FROM generate_series(1,$n+1) id WHERE id<>$cancelled)
    SELECT count(*),coalesce($1-min(CASE WHEN id IN ($corrected,$n+1) THEN $last ELSE $first END),0)
    FROM (TABLE expected EXCEPT ALL SELECT * FROM till WHERE $2) missing"
}
observed=$(now)
[ "$observed" -gt "$last" ] && [ "$last" -ge "$first" ] || exit 1
metrics=$(measure_loss "$observed" true)
lost=${metrics%|*}
loss=${metrics#*|}
[ "$(PGUSER=clerk sql 'SELECT count(*) FROM till')" = "$n" ]
elapsed=$(($(now) - start))
[ "$elapsed" -ge 0 ] && [ "$loss" -ge 0 ] || exit 1
rpo=met
rto=met
[ "$loss" -le 5000 ] || rpo=missed
[ "$elapsed" -le 30000 ] || rto=missed
echo "lost_orders=$lost loss_window_ms=$loss RPO=$rpo elapsed_ms=$elapsed RTO=$rto"
[ "$lost" = 0 ]
# Hide just the newest sale from a second read, 5001 ms after its acknowledgment.
[ "$(measure_loss "$((last + 5001))" "id<>$n+1")" = '1|5001' ]
echo 'Synthetic missing sale detected at 5001 ms.'
echo "Verified $release $event PITR."
