#!/bin/bash
set -euo pipefail
[[ ${MIGRATION_DRILL:-} == disposable ]] || exit 2
[[ $DRILL_ROWS =~ ^[1-9][0-9]{0,5}$ ]] && ((DRILL_ROWS <= 100000)) || exit 2

sql() { psql -XqAtw -v ON_ERROR_STOP=1 -h "$1" -c "$2"; }
await_replica() {
    for attempt in {1..150}; do
        if [[ $(sql destination "$1") == t ]]; then return; fi
        sleep .1
    done
    echo "Standby timed out waiting for $1" >&2
    exit 1
}
endpoint() {
    printf '[checkout]\nhost=%s\nuser=cashier\ndbname=postgres\n' "$1" > "$PGSERVICEFILE"
}
app() { PGSERVICE=checkout psql -XqAtw -v ON_ERROR_STOP=1 -c "$1"; }
last=$((DRILL_ROWS + 1))
retry="INSERT INTO payments VALUES ($last,$last*7) ON CONFLICT (request_id) DO NOTHING RETURNING request_id"

if [[ $1 == drain ]]; then
    await_replica "SELECT pg_is_in_recovery() AND EXISTS (SELECT FROM pg_stat_wal_receiver WHERE status='streaming')"
    psql -Xqw -h source -v ON_ERROR_STOP=1 << 'SQL'
\getenv pass PGPASSWORD
CREATE ROLE cashier LOGIN PASSWORD :'pass';
CREATE TABLE payments(request_id integer PRIMARY KEY, cents integer NOT NULL);
GRANT SELECT, INSERT ON payments TO cashier;
SQL
    endpoint source
    [[ $(app 'SELECT inet_server_addr()') == "$(sql source 'SELECT inet_server_addr()')" ]]
    sql destination 'SELECT pg_wal_replay_pause()'
    await_replica "SELECT pg_get_wal_replay_pause_state()='paused'"
    app "INSERT INTO payments SELECT n,n*7 FROM generate_series(1,$DRILL_ROWS)n"
    # Lose the last reply. No further requests until the new endpoint is ready.
    app "$retry" > /dev/null
    target=$(sql source 'SELECT pg_current_wal_flush_lsn()')
    lag="SELECT pg_wal_lsn_diff('$target',pg_last_wal_replay_lsn())"
    bytes=$(sql destination "$lag")
    ((bytes > 0))
    echo "Source drained at $target. Standby behind by $bytes bytes."
    sql destination 'SELECT pg_wal_replay_resume()'
    await_replica "SELECT pg_is_in_recovery() AND pg_last_wal_replay_lsn()>='$target'"
    echo "Replay reached $(sql destination 'SELECT pg_last_wal_replay_lsn()'). Zero bytes outstanding through $target."
    exit 0
fi

[[ $1 == promote ]]
if app 'SELECT 1'; then
    echo 'Old service still reachable. Refusing promotion.' >&2
    exit 1
fi
echo 'Source stopped and checkout disconnected.'
[[ $(sql destination 'SELECT pg_promote(true,30)') == t ]]
endpoint destination
[[ $(app "SELECT current_user='cashier' AND NOT pg_is_in_recovery() AND inet_server_addr()=
    '$(sql destination 'SELECT inet_server_addr()')'::inet") == t ]]
[[ $(app "SELECT cents FROM payments WHERE request_id=$last") == $((last * 7)) ]]
inserted=$(app "$retry")
[[ -z $inserted ]]
echo "Reconnected to destination. Request $last present before retry. Retry inserted zero rows."
next=$((last + 1))
app "INSERT INTO payments VALUES ($next,$next*7)"
[[ $(app "SELECT count(*) FROM payments FULL JOIN generate_series(1,$next)n ON n=request_id
    WHERE request_id IS NULL OR n IS NULL OR cents<>n*7") == 0 ]]
[[ $(app 'SELECT count(*) FROM payments') == "$next" ]]
echo "Verified $next unique payments with no missing, extra or incorrect effects."
