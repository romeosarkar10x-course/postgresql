# Source inside a disposable postgres:17 container running as postgres.
set -eu
work=$(mktemp -d)
export PGHOST="$work" PGDATABASE=postgres PGUSER=postgres
cluster="$work/data"
cleanup() {
    for dir in "$cluster" "$work/standby"; do
        pg_ctl -D "$dir" -m immediate -w stop > /dev/null 2>&1 || true
    done
    rm -rf "$work"
}
trap cleanup EXIT
initdb -D "$cluster" --no-locale -A trust > /dev/null
echo "listen_addresses = ''" >> "$cluster/postgresql.conf"
echo "unix_socket_directories = '$work'" >> "$cluster/postgresql.conf"
pg_ctl -D "$cluster" -l "$work/log" -w start > /dev/null
sql() { psql -XAtq -v ON_ERROR_STOP=1 -c "$1"; }
await_sql() {
    for attempt in $(seq 1 100); do
        if [ "$(sql "$1")" = t ]; then return; fi
        sleep .1
    done
    echo "Checkpoint not reached: $1" >&2
    exit 1
}

# Keep one writer open until the observer has verified the checkpoint.
open_writer() {
    mkfifo "$work/input"
    PGAPPNAME=writer psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose < "$work/input" > "$work/writer.log" 2>&1 &
    writer=$!
    exec 3> "$work/input"
    echo "$1" >&3
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='writer' AND state='idle in transaction')"
}
finish_writer() {
    echo "$1" >&3
    exec 3>&-
    wait "$writer" || {
        cat "$work/writer.log"
        return 1
    }
    rm "$work/input"
}
