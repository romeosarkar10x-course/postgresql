#!/bin/sh
# A fresh, throwaway server. The course database and its volumes are never mounted here.
set -eu
work=$(mktemp -d)
export PGHOST="$work" PGDATABASE=postgres PGUSER=postgres
live="$work/live"
base="$work/backup"
archive="$work/archive"
mkdir "$archive"
trap 'pg_ctl -D "$live" -m immediate stop >/dev/null 2>&1 || true; pg_ctl -D "$base" -m immediate stop >/dev/null 2>&1 || true' EXIT
initdb -D "$live" -A trust --no-locale > /dev/null
cat >> "$live/postgresql.conf" << CONFIG
listen_addresses = ''
unix_socket_directories = '$work'
archive_mode = on
archive_command = 'test -f "$archive/%f" || cp "%p" "$archive/%f"'
synchronous_commit = on
CONFIG
pg_ctl -D "$live" -l "$work/live.log" -w start > /dev/null
run_sql() { psql -X -v ON_ERROR_STOP=1 -Atq -c "$1"; }
run_sql "CREATE TABLE receipts (id integer PRIMARY KEY, merchant text NOT NULL)"
pg_basebackup -h "$PGHOST" -D "$base" -X stream --checkpoint=fast
run_sql "INSERT INTO receipts VALUES (1,'Paper Moon')"

echo 'Receipt 1 committed. Receipt 2 is being entered. Predict the ledger after restart.'
PGAPPNAME=unfinished_receipt psql -X -q -v ON_ERROR_STOP=1 \
    -c "BEGIN; INSERT INTO receipts VALUES (2,'Lantern House'); SELECT pg_sleep(90);" \
    > "$work/clerk.log" 2>&1 &
clerk=$!
attempt=0
until [ "$(run_sql "SELECT count(*) FROM pg_stat_activity WHERE application_name='unfinished_receipt' AND wait_event='PgSleep'")" = 1 ]; do
    attempt=$((attempt + 1))
    [ "$attempt" -lt 30 ] || {
        echo 'The second clerk did not reach the open transaction.' >&2
        exit 1
    }
    sleep 1
done

pg_ctl -D "$live" -m immediate -w stop > /dev/null
wait "$clerk" || true
pg_ctl -D "$live" -l "$work/live.log" -w start > /dev/null
psql -X -c 'TABLE receipts'
[ "$(run_sql 'SELECT array_agg(id ORDER BY id) FROM receipts')" = '{1}' ]
grep -E 'redo starts|redo done|database system was interrupted|automatic recovery' "$work/live.log" || true

run_sql "SELECT pg_create_restore_point('market_closed')"
echo 'Receipt 3 arrives after closing. Predict the ledger at the named restore point.'
run_sql "INSERT INTO receipts VALUES (3,'Copper Kettle')"
run_sql "SELECT pg_create_restore_point('late_boat')"
run_sql "INSERT INTO receipts VALUES (4,'Glass Gull')"
case "${TARGET:-market_closed}" in
    market_closed) expected='{1}' ;;
    late_boat) expected='{1,3}' ;;
    *) exit 2 ;;
esac
segment=$(run_sql 'SELECT pg_walfile_name(pg_current_wal_insert_lsn())')
run_sql 'SELECT pg_switch_wal()'
attempt=0
while [ ! -f "$live/pg_wal/archive_status/$segment.done" ]; do
    attempt=$((attempt + 1))
    [ "$attempt" -lt 60 ] || {
        echo 'WAL archiving timed out.' >&2
        exit 1
    }
    sleep 1
done
pg_ctl -D "$live" -m fast -w stop > /dev/null
cat >> "$base/postgresql.conf" << CONFIG
restore_command = 'cp "$archive/%f" "%p"'
recovery_target_name = '${TARGET:-market_closed}'
recovery_target_action = 'promote'
CONFIG
touch "$base/recovery.signal"
pg_ctl -D "$base" -l "$work/restore.log" -w start > /dev/null || {
    cat "$work/restore.log"
    exit 1
}
attempt=0
until [ "$(run_sql 'SELECT pg_is_in_recovery()')" = f ]; do
    attempt=$((attempt + 1))
    [ "$attempt" -lt 60 ] || {
        cat "$work/restore.log"
        exit 1
    }
    sleep 1
done
psql -X -c 'TABLE receipts'
[ "$(run_sql 'SELECT array_agg(id ORDER BY id) FROM receipts')" = "$expected" ]
echo "Verified ${TARGET:-market_closed} with $expected. Explain which transactions survived."
