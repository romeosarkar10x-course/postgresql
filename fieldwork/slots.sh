#!/bin/sh
set -eu
release=$1
kind=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
awk '$2=="/quota" && $3=="tmpfs" {ok=1} END {exit !ok}' /proc/self/mounts
[ "$(df -Pk /quota | awk 'NR==2 {print $2,$3}')" = '229376 0' ]
[ "$(stat -c %d /quota)" != "$(stat -c %d "$work")" ]
export PGOPTIONS='-c statement_timeout=20s'
sql "CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk;
     CREATE TABLE receipts(id int PRIMARY KEY)"
PGUSER=clerk psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
[ "$(sql "SELECT bool_and(alert(s) IS NOT DISTINCT FROM expected)
    FROM (VALUES (NULL,'lost'),(-1,'critical'),(0,'critical'),(1,'warn'),
          (33554432,'warn'),(33554433,'clear'),(4294967296,'clear')) cases(s,expected)")" = t ] || {
    echo 'Incorrect slot alert.'
    exit 1
}

pg_ctl -D "$cluster" -m fast -w stop
cp -r "$cluster/pg_wal" /quota/
mv "$cluster/pg_wal" "$work/original"
ln -s /quota/pg_wal "$cluster/pg_wal"
cat >> "$cluster/postgresql.conf" << CONFIG
wal_level = logical
max_slot_wal_keep_size = '64MB'
min_wal_size = '32MB'
autovacuum = off
CONFIG
pg_ctl -D "$cluster" -l "$work/log" -w start
verify_copy

seed() {
    if [ "$kind" = physical ]; then
        pg_basebackup -D "$work/standby" -R -C -S till -X stream --checkpoint=fast
        pg_ctl -D "$work/standby" -o '-p 5433' -l "$work/standby.log" -w start
        await_sql "SELECT active AND restart_lsn IS NOT NULL FROM pg_replication_slots WHERE slot_name='till'"
    else
        sql "SELECT * FROM pg_create_logical_replication_slot('till','test_decoding')"
    fi
}
decode() {
    sql "SELECT data FROM pg_logical_slot_get_changes('till',NULL,NULL)
        WHERE data LIKE 'table public.receipts:%'"
}
sale() {
    sql "INSERT INTO receipts VALUES ($1)"
    echo "$1" >> "$work/ledger"
}
seed
sale 1
if [ "$kind" = physical ]; then
    PGPORT=5433 await_sql 'SELECT pg_is_in_recovery() AND max(id)=1 FROM receipts'
    pg_ctl -D "$work/standby" -m fast -w stop
    mv "$work/standby" "$work/stale"
else
    [ "$(decode)" = 'table public.receipts: INSERT: id[integer]:1' ]
fi
await_sql "SELECT NOT active AND slot_type='$kind' FROM pg_replication_slots WHERE slot_name='till'"
# Track one pinned restart position and the corresponding catalog horizon.
snapshot() {
    sql "SELECT restart_lsn,coalesce(catalog_xmin::text,'none'),coalesce(age(catalog_xmin),0),
        pg_wal_lsn_diff(pg_current_wal_insert_lsn(),restart_lsn),safe_wal_size,alert(safe_wal_size)
        FROM pg_replication_slots WHERE slot_name='till' AND NOT active"
}
sample() {
    row=$(snapshot)
    IFS='|' read -r restart horizon age retained safe level << ROW
$row
ROW
    free=$(df -Pk /quota | awk 'NR==2 {print $4}')
    echo "$1 restart=$restart catalog=$horizon age=$age retained_bytes=$retained safe_bytes=$safe free_kib=$free alert=$level"
    [ "$level" = "$1" ] && [ "$free" -gt 0 ] || exit 1
}
sample clear
pin=$restart catalog=$horizon initial_age=$age initial_bytes=$retained initial_free=$free
start=$(date +%s%N)
# Generate real WAL without growing a heap or advancing LSN across empty segments.
pressure() {
    sql "SELECT count(pg_logical_emit_message(false,'load',repeat('x',1048576))) FROM generate_series(1,$1)"
}
sale 2
pressure 52
sample warn
end=$(date +%s%N)
[ "$restart" = "$pin" ] && [ "$catalog" = "$horizon" ] && [ "$retained" -gt "$initial_bytes" ] || exit 1
if [ "$kind" = logical ]; then
    [ "$age" -gt "$initial_age" ]
else
    [ "$catalog" = none ]
fi
awk -v delta="$((initial_free - free))" -v free="$free" -v ns="$((end - start))" 'BEGIN {
    if (delta<=0 || ns<=0) exit 1
    rate=delta*1e9/ns
    printf "used_delta_kib=%d elapsed_ns=%.0f kib_per_s=%.3f disk_seconds=%.6f\n",delta,ns,rate,free/rate
}'
sale 3
pressure 48
sample critical
[ "$restart" = "$pin" ] && [ "$retained" -gt 67108864 ] || exit 1
sql 'CHECKPOINT'
[ "$(sql "SELECT wal_status,invalidation_reason,restart_lsn IS NULL,alert(safe_wal_size)
    FROM pg_replication_slots WHERE slot_name='till'")" = 'lost|wal_removed|t|lost' ]
echo 'checkpoint status=lost reason=wal_removed'
sql "SELECT pg_drop_replication_slot('till')"
[ "$(sql 'SELECT count(*) FROM pg_replication_slots')" = 0 ]
seed
sale 4
[ "$(sql 'SELECT id FROM receipts ORDER BY id')" = "$(cat "$work/ledger")" ]
if [ "$kind" = physical ]; then
    PGPORT=5433 await_sql 'SELECT pg_is_in_recovery() AND max(id)=4 FROM receipts'
    [ "$(PGPORT=5433 sql 'SELECT id FROM receipts ORDER BY id')" = "$(cat "$work/ledger")" ]
    echo "Verified $release physical receipts=1,2,3,4 missing=none."
else
    [ "$(decode)" = 'table public.receipts: INSERT: id[integer]:4' ]
    echo "Verified $release logical receipts=1,4 missing=2,3."
fi
