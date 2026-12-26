#!/bin/sh
set -eu
release=$1
source=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$source" in
    table | temp | log) capacity=8192 ;;
    wal) capacity=98304 ;;
    *) exit 2 ;;
esac
awk '$2=="/quota" && $3=="tmpfs" {ok=1} END {exit !ok}' /proc/self/mounts
[ "$(df -Pk /quota | awk 'NR==2 {print $2,$3}')" = "$capacity 0" ]
[ "$(stat -c %d /quota)" != "$(stat -c %d "$work")" ]
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
export PGOPTIONS='-c statement_timeout=15s'
free() { df -Pk /quota | awk 'NR==2 {print $4}'; }

# Use the second cleanup slot for an independent monitoring database.
monitor=$work/standby
initdb -D "$monitor" --no-locale -A trust > /dev/null
start_monitor() {
    pg_ctl -D "$monitor" -o "-p 5433 -k $work -h ''" -l "$work/monitor.log" -w start > /dev/null
    [ "$(PGPORT=5433 sql 'SHOW data_directory')" = "$monitor" ]
}
start_monitor
PGPORT=5433 sql "CREATE ROLE observer LOGIN; GRANT CREATE ON SCHEMA public TO observer"
PGPORT=5433 PGUSER=observer psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
pressure() { PGPORT=5433 PGUSER=observer sql "SELECT pressure($1,$2)"; }
[ "$(PGPORT=5433 PGUSER=observer sql "SELECT bool_and(pressure(f,c) IS NOT DISTINCT FROM expected)
    FROM (VALUES (0,100,'fire'),(25,100,'fire'),(26,100,'clear'),(25,101,'fire'),
          (100,100,'clear'),(24577,98304,'clear'),(24576,98304,'fire')) cases(f,c,expected)")" = t ] || {
    echo 'Expected an inclusive quarter-free threshold.'
    exit 1
}
# Deliver through a local pipe to a separate receiver outside the quota.
mkfifo "$work/channel"
head -n 3 "$work/channel" > "$work/inbox" &
receiver=$!
exec 4> "$work/channel"
sample() {
    available=$(free)
    echo "$source|$1|$available|$capacity"
    state=$(pressure "$available" "$capacity") || return 1
    [ "$state" = "$2" ] || exit 1
    echo "$source|$state" >&4
}
echo 'source|phase|available_kib|capacity_kib'
sample initial clear
pg_ctl -D "$monitor" -m fast -w stop > /dev/null
if sample outage clear 2> "$work/outage"; then exit 1; fi
grep -q '5433' "$work/outage"
echo 'Monitoring offline. Sample missed.'

sql "CREATE TABLE receipts(id int PRIMARY KEY, label text);
     INSERT INTO receipts VALUES (1,'paid')"
restart() {
    pg_ctl -D "$cluster" -l "$work/log" -w start > /dev/null
    verify_copy
}
expect_full() {
    if psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$1" > "$work/error" 2>&1; then exit 1; fi
    cat "$work/error"
    grep -q '53100:.*No space left on device' "$work/error"
    grep -Fq "$2" "$work/error"
}
emit() {
    sql "DO \$\$ BEGIN FOR i IN 1..$1 LOOP RAISE LOG '%', repeat('x',4000); END LOOP; END \$\$"
}
await_log() {
    for attempt in $(seq 1 100); do
        if grep -Fq "$1" "$2"; then return; fi
        sleep .05
    done
    echo "Missing log marker $1 in $2" >&2
    exit 1
}
rotate() {
    sql "ALTER SYSTEM SET log_filename='$1.log'"
    sql 'SELECT pg_reload_conf()' > /dev/null
    await_sql "SELECT current_setting('log_filename')='$1.log'"
    [ "$(sql 'SELECT pg_rotate_logfile()')" = t ]
    await_sql "SELECT pg_current_logfile()='/quota/$1.log'"
}
case "$source" in
    table | temp)
        mkdir /quota/yard
        sql "CREATE TABLESPACE yard LOCATION '/quota/yard'"
        [ "$(readlink -f "$cluster/pg_tblspc/$(sql "SELECT oid FROM pg_tablespace WHERE spcname='yard'")")" = /quota/yard ]
        if [ "$source" = table ]; then
            sql "CREATE TABLE freight(id int, cargo text) TABLESPACE yard;
                 ALTER TABLE freight ALTER COLUMN cargo SET STORAGE PLAIN;
                 INSERT INTO freight SELECT i,repeat('a',5000) FROM generate_series(1,832) i"
            path=$(sql "SELECT pg_relation_filepath('freight')")
            echo "freight $path $(sql "SELECT pg_relation_size('freight')") bytes"
            expect_full "INSERT INTO freight SELECT i,repeat('b',5000) FROM generate_series(833,1500) i" "$path"
        else
            # Keep the first sort open through the second backend's error and the monitor restart.
            spill="SELECT i,repeat(md5(i::text),32) AS payload FROM generate_series(1,6500) i ORDER BY payload"
            export PGOPTIONS="$PGOPTIONS -c temp_tablespaces=yard -c work_mem=64kB -c max_parallel_workers_per_gather=0"
            open_writer "BEGIN; DECLARE spool CURSOR FOR $spill; FETCH 1 FROM spool;"
            sql "SELECT name,size FROM pg_ls_tmpdir((SELECT oid FROM pg_tablespace WHERE spcname='yard'))"
            expect_full "$spill" 'pgsql_tmp'
        fi
        ;;
    log)
        cat >> "$cluster/postgresql.conf" << 'CFG'
logging_collector=on
log_directory='/quota'
log_filename='expired.log'
log_rotation_age=0
log_rotation_size=0
log_statement='all'
log_parameter_max_length=0
CFG
        pg_ctl -D "$cluster" -m fast -w stop > /dev/null
        restart
        [ "$(sql 'SELECT pg_current_logfile()')" = /quota/expired.log ]
        emit 1600
        rotate retained
        psql -XAtq -v ON_ERROR_STOP=1 > "$work/probe" << 'SQL'
\bind 'FAKE-private-739'
SELECT length($1::text) AS redaction_probe \g
SQL
        [ "$(cat "$work/probe")" = 16 ]
        await_log 'redaction_probe' /quota/retained.log
        rotate active
        if grep -Fq 'FAKE-private-739' /quota/*.log; then exit 1; fi
        digest=$(sha256sum /quota/retained.log)
        emit 700
        for attempt in $(seq 1 100); do
            [ "$(free)" != 0 ] || break
            sleep .05
        done
        [ "$(free)" = 0 ]
        du -k /quota/*.log
        ;;
    wal)
        pg_ctl -D "$cluster" -m fast -w stop > /dev/null
        # Relocate the complete, stopped WAL directory and preallocate emergency headroom.
        mv "$cluster/pg_wal" /quota/wal
        ln -s /quota/wal "$cluster/pg_wal"
        dd if=/dev/zero of=/quota/reserve bs=1M count=48 status=none
        echo 'restart_after_crash=off' >> "$cluster/postgresql.conf"
        restart
        [ "$(readlink -f "$cluster/pg_wal")" = /quota/wal ]
        sql "SELECT name,size FROM pg_ls_waldir()"
        if sql "DO \$\$ BEGIN FOR i IN 1..6 LOOP
              PERFORM pg_logical_emit_message(false,'quota','switch');
              PERFORM pg_switch_wal(); END LOOP; END \$\$" > "$work/error" 2>&1; then exit 1; fi
        for attempt in $(seq 1 100); do
            [ -e "$cluster/postmaster.pid" ] || break
            sleep .1
        done
        [ ! -e "$cluster/postmaster.pid" ]
        grep -E 'PANIC:.*pg_wal.*No space left on device' "$work/log"
        du -k /quota/wal
        ;;
esac
# Keep the monitor from holding the cursor session open.
start_monitor 3>&-
sample resumed fire
case "$source" in
    table)
        sql 'ALTER TABLE freight SET TABLESPACE pg_default'
        [ "$(sql "SELECT pg_relation_filepath('freight') LIKE 'base/%'")" = t ]
        sql 'CHECKPOINT'
        ;;
    temp)
        finish_writer 'ROLLBACK;'
        [ "$(sql "SELECT count(*) FROM pg_ls_tmpdir((SELECT oid FROM pg_tablespace WHERE spcname='yard'))")" = 0 ]
        ;;
    log)
        [ "$(sql 'SELECT pg_current_logfile()')" = /quota/active.log ]
        rm /quota/expired.log
        [ "$digest" = "$(sha256sum /quota/retained.log)" ]
        ;;
    wal) rm /quota/reserve ;;
esac
if [ "$source" != wal ]; then pg_ctl -D "$cluster" -m fast -w stop > /dev/null; fi
restart
[ "$(sql "SELECT count(*)=1 AND bool_and(id=1 AND label='paid') FROM receipts")" = t ]
sql "INSERT INTO receipts VALUES (2,'new')"
case "$source" in
    table)
        [ "$(sql "SELECT count(*)=832 AND count(DISTINCT id)=832 AND
            bool_and(id BETWEEN 1 AND 832 AND cargo=repeat('a',5000)) FROM freight")" = t ]
        sql "SELECT pg_relation_filepath('freight')"
        ;;
    temp)
        [ "$(sql "SELECT count(*) FROM ($spill) sorted")" = 6500 ]
        echo 'Retried sort returned 6500 rows.'
        ;;
    log)
        sql "DO \$\$ BEGIN RAISE LOG 'collector recovered'; END \$\$"
        await_log 'LOG:  collector recovered' /quota/active.log
        [ "$digest" = "$(sha256sum /quota/retained.log)" ]
        ;;
    wal)
        grep -F 'automatic recovery in progress' "$work/log"
        sql "SELECT name,size FROM pg_ls_waldir()"
        ;;
esac
sample recovered clear
exec 4>&-
wait "$receiver"
cat "$work/inbox"
[ "$(cat "$work/inbox")" = "$source|clear
$source|fire
$source|clear" ]
echo "Verified $release $source quota."
