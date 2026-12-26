#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
case "$site" in
    harbour) units=7 ;;
    depot) units=19 ;;
esac
export PGOPTIONS='-c statement_timeout=20s'
sql 'CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk;
CREATE TABLE manifest(units int NOT NULL); INSERT INTO manifest VALUES(1)'
PGUSER=clerk psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
# Test boundary cases independently of background WAL traffic.
[ "$(sql "SELECT eligible('1/0','1/0'), eligible('0/10','0/F'),
    eligible('0/FFFFFFFF','1/0'), eligible(NULL,'1/0'), eligible('1/0',NULL)")" = 't|t|f|f|f' ] || {
    echo 'Expected inclusive LSN comparison with unknown positions denied.' >&2
    exit 1
}
pg_basebackup -D "$work/standby" -X stream -R --checkpoint=fast
pg_ctl -D "$work/standby" -o "-p 5433" -l "$work/replica" -w start
await_sql "SELECT EXISTS(SELECT FROM pg_stat_replication WHERE state='streaming')"
read_units='SELECT units FROM manifest'
[ "$(PGPORT=5433 sql "$read_units")" = 1 ]
PGPORT=5433 sql 'SELECT pg_wal_replay_pause()'
PGPORT=5433 await_sql "SELECT pg_get_wal_replay_pause_state()='paused'"

open_writer "BEGIN ISOLATION LEVEL REPEATABLE READ; $read_units;"
reader=$(sql "SELECT pid FROM pg_stat_activity WHERE application_name='writer' AND backend_xmin IS NOT NULL")
[ -n "$reader" ]
sql "UPDATE manifest SET units=$units"
required=$(sql 'SELECT pg_current_wal_flush_lsn()')
PGPORT=5433 await_sql "SELECT pg_last_wal_receive_lsn()>='$required'"
[ "$(PGPORT=5433 sql "$read_units")" = 1 ]
route() {
    replayed=$(PGPORT=5433 sql 'SELECT pg_last_wal_replay_lsn()')
    case "$(sql "SELECT eligible('$replayed','$required')")" in
        t) port=5433 ;;
        f) port=5432 ;;
        *) exit 1 ;;
    esac
    result=$(PGPORT=$port sql "$read_units")
    echo "replayed $replayed required $required port $port units $result"
    [ "$port" = "$1" ] && [ "$result" = "$units" ] || exit 1
}
echo 'Received the commit but still reading 1 on standby.'
route 5432
PGPORT=5433 sql 'SELECT pg_wal_replay_resume()'
PGPORT=5433 await_sql "SELECT pg_last_wal_replay_lsn()>='$required'"
route 5433

# Even a primary read can be stale inside an earlier snapshot.
echo "$read_units; ROLLBACK; SET application_name='released'; $read_units;" >&3
await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE pid=$reader AND application_name='released'
    AND state='idle' AND backend_xmin IS NULL AND xact_start IS NULL)"
finish_writer ''
[ "$(cat "$work/writer.log")" = "1
1
$units" ]
echo "Snapshot held 1 through replay, released to $units."

# Each line occupies 4096 bytes. A FIFO with no draining reader fills
# first, then the socket fills and COPY itself has to wait.
copy="COPY (SELECT repeat('x',4095) FROM generate_series(1,32768)) TO STDOUT"
mkfifo "$work/export"
PGAPPNAME=export psql -Xq -v ON_ERROR_STOP=1 -c "$copy" > "$work/export" &
consumer=$!
exec 4< "$work/export"
blocked="FROM pg_stat_activity a JOIN pg_stat_progress_copy c USING(pid)
    WHERE a.application_name='export' AND a.wait_event='ClientWrite' AND a.backend_xmin IS NOT NULL"
previous=0
for mib in 0 16 32 48; do
    if [ "$mib" -gt 0 ]; then
        dd bs=65536 count=256 iflag=fullblock status=none <&4 > /dev/null
    fi
    await_sql "SELECT EXISTS(SELECT $blocked AND c.tuples_processed>$previous)"
    previous=$(sql "SELECT tuples_processed FROM pg_stat_progress_copy")
    [ "$previous" -lt 32768 ]
    peak=$(awk '/^VmHWM:/ {print $2}' "/proc/$consumer/status")
    [ "$peak" -gt 0 ] && [ "$peak" -le 32768 ] || exit 1
    echo "ClientWrite after $mib MiB, $previous rows, client peak $peak KiB"
done
kill -KILL "$consumer"
status=0
wait "$consumer" || status=$?
[ "$status" = 137 ]
exec 4<&-
await_sql "SELECT NOT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='export')
    AND NOT EXISTS(SELECT FROM pg_stat_progress_copy)"
# The prefix was discarded. Publish success only after both the fresh
# client and the bounded line validator finish the complete export.
psql -Xq -v ON_ERROR_STOP=1 -c "$copy" > "$work/export" &
retry=$!
awk 'length != 4095 || /[^x]/ {exit 1} END {if (NR != 32768) exit 1}' < "$work/export"
wait "$retry"
[ "$(sql "$read_units")" = "$units" ]
echo "Verified $release $site disconnect cleanup and complete 128 MiB retry."
