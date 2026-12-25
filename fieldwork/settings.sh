#!/bin/sh
# Run only inside the offline runner. All numeric work_mem values below are kB.
set -eu
release=$1
db=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$db" in
    harbour)
        system=8192
        connections=110
        database=10240
        role=12288
        session=14336
        ;;
    depot)
        system=6144
        connections=120
        database=9216
        role=15360
        session=20480
        ;;
    *) exit 2 ;;
esac
restart() {
    pg_ctl -D "$cluster" -m fast -w stop > /dev/null
    pg_ctl -D "$cluster" -l "$work/log" -w start "$@" > /dev/null
    verify_copy
}
reload() {
    [ "$(sql 'SELECT pg_reload_conf()')" = t ]
}
expect() {
    echo "$1 $2"
    if [ "$2" != "$3" ]; then
        echo "Expected $3" >&2
        exit 1
    fi
}
memory="SELECT setting,source,coalesce(regexp_replace(sourcefile,'.*/',''),'-')
    FROM pg_settings WHERE name='work_mem'"
slots="SELECT setting,context,pending_restart FROM pg_settings WHERE name='max_connections'"
client() {
    expect "$1@$2" "$(psql -XAtq -v ON_ERROR_STOP=1 -U "$1" -d "$2" -c "$memory")" "$3"
}
answer() {
    # Each phase runs in a new connection. Append probes to the session phase only.
    apply=$1
    local_session=$2
    login=$3
    target=$4
    shift 4
    psql -XAtq -v ON_ERROR_STOP=1 -v apply="$apply" -v session="$local_session" -U "$login" -d "$target" -f /answer.sql "$@"
}
expect release "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" "$release"
sql 'CREATE ROLE clerk LOGIN'
sql "CREATE DATABASE $db"
baseline=$(sql "$memory")
initial=$(sql "$slots")
echo "Baseline $baseline / $initial"
cp "$cluster/postgresql.conf" "$work/original"
echo "include = 'dispatch.conf'" >> "$cluster/postgresql.conf"
include=$cluster/dispatch.conf
echo "work_mem = '5MB'" > "$include"
reload
await_sql "SELECT setting='5120' FROM pg_settings WHERE name='work_mem'"
client postgres postgres '5120|configuration file|dispatch.conf'

echo "work_mem = 'bad_unit'" > "$include"
diagnosis=$(sql "SELECT sourceline,name,setting,error FROM pg_file_settings
    WHERE sourcefile='$include' AND error IS NOT NULL")
echo "dispatch.conf line $diagnosis"
case "$diagnosis" in '1|work_mem|bad_unit|'?*) ;; *) exit 1 ;; esac
reload
for attempt in $(seq 1 100); do
    if grep -q 'invalid value for parameter "work_mem": "bad_unit"' "$work/log"; then break; fi
    sleep .1
done
grep 'invalid value for parameter "work_mem": "bad_unit"' "$work/log"
client postgres postgres '5120|configuration file|dispatch.conf'
echo "work_mem = '5MB'" > "$include"
answer true false postgres postgres
expect 'restart request' "$(sql "SELECT count(*) FROM pg_file_settings
    WHERE sourcefile='$cluster/postgresql.auto.conf' AND name='max_connections'")" 1
reload
await_sql "SELECT pending_restart FROM pg_settings WHERE name='max_connections'"
expect reload "$(sql "$slots")" "100|postmaster|t"
client postgres postgres "$system|configuration file|postgresql.auto.conf"

restart -o '-c work_mem=7MB'
expect restart "$(sql "$slots")" "$connections|postmaster|f"
client postgres postgres '7168|command line|-'
client postgres "$db" "$database|database|-"
client clerk postgres "$role|user|-"
winner="$role|user|-"
if [ "$db" = depot ]; then winner='18432|database user|-'; fi
client clerk "$db" "$winner"
answer false true clerk "$db" -c "$memory" -c 'RESET work_mem' -c "$memory" > "$work/session"
expect session "$(tail -2 "$work/session")" "$session|session|-
$winner"
client clerk "$db" "$winner"

restart
client postgres postgres "$system|configuration file|postgresql.auto.conf"
answer false false postgres postgres
expect defaults "$(sql 'SELECT count(*) FROM pg_db_role_setting')" 0
expect overrides "$(sql "SELECT count(*) FROM pg_file_settings WHERE sourcefile='$cluster/postgresql.auto.conf'")" 0
cp "$work/original" "$cluster/postgresql.conf"
rm "$include"
restart
expect restored "$(sql "$slots")" "$initial"
client postgres postgres "$baseline"
client clerk "$db" "$baseline"
echo "Verified $release $db settings and restored baseline."
