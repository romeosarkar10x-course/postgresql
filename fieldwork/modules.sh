#!/bin/sh
set -eu
release=$1
lab_major=${release%.*}
export PATH=/opt/course/bin:/usr/bin:/bin LD_LIBRARY_PATH=/opt/course/lib
. /fieldwork/cluster.sh
trap 'status=$?; if [ "$status" != 0 ]; then cat "$work/log" >&2; fi; cleanup' EXIT
[ "$(sql 'SHOW server_version')" = "$release-course" ]
[ "$(sql 'SHOW debug_assertions')" = on ]
mkdir "$cluster/dispatch"
cat >> "$cluster/postgresql.conf" << 'CONF'
shared_preload_libraries = 'lab_worker'
wal_level = logical
output_plugin_libraries = 'lab_output'
wal_keep_size = '64MB'
archive_mode = on
archive_library = 'lab_archive'
CONF
if [ "$lab_major" = 18 ]; then
    sql 'CREATE ROLE courier LOGIN'
    echo "oauth_validator_libraries = 'lab_validator'" >> "$cluster/postgresql.conf"
    echo 'local postgres courier oauth issuer="https://fixture.invalid" scope="dispatch"' > "$cluster/pg_hba.conf"
    echo 'local all postgres trust' >> "$cluster/pg_hba.conf"
fi
pg_ctl -D "$cluster" -l "$work/log" -w restart
verify_copy
reject() {
    expected=$1
    shift
    if "$@" > "$work/error" 2>&1; then exit 1; fi
    cat "$work/error"
    grep -Fq "$expected" "$work/error"
}

sql "CREATE FUNCTION handle() RETURNS language_handler AS 'lab_language','lab_handler' LANGUAGE C;
     CREATE LANGUAGE dispatch HANDLER handle;
     CREATE FUNCTION good() RETURNS text AS 'dispatch' LANGUAGE dispatch;
     CREATE FUNCTION bad() RETURNS text AS 'guess' LANGUAGE dispatch;
     CREATE FUNCTION wrong() RETURNS integer AS 'dispatch' LANGUAGE dispatch"
reject 'unknown dispatch instruction' sql 'SELECT bad()'
reject 'expected a scalar function' sql 'SELECT wrong()'
[ "$(sql 'SELECT good()')" = ready ]
sql 'DROP LANGUAGE dispatch CASCADE; DROP FUNCTION handle()'

sql 'CREATE TABLE parcels(id int)'
sql "SELECT slot_name FROM pg_create_logical_replication_slot('dispatch','lab_output')"
sql 'BEGIN; INSERT INTO parcels VALUES (1); ROLLBACK'
sql 'INSERT INTO parcels VALUES (2)'
lsn=$(sql "SELECT confirmed_flush_lsn FROM pg_replication_slots WHERE slot_name='dispatch'")
reject 'dispatch stream takes no options' sql "SELECT * FROM pg_logical_slot_get_changes('dispatch',NULL,NULL,'bad','1')"
[ "$(sql "SELECT confirmed_flush_lsn='$lsn' AND NOT active FROM pg_replication_slots WHERE slot_name='dispatch'")" = t ]
closed=$(grep -c 'dispatch stream closed' "$work/log" || true)
stream=$(sql "SELECT data FROM pg_logical_slot_get_changes('dispatch',NULL,NULL)")
echo "$stream"
[ "$stream" = 'begin
parcels
commit' ]
[ "$(grep -c 'dispatch stream closed' "$work/log")" -gt "$closed" ]
sql "SELECT pg_drop_replication_slot('dispatch')"

if [ "$lab_major" = 18 ]; then
    reject 'OAuth bearer authentication failed' lab_login denied
    reject 'OAuth bearer authentication failed' lab_login other
    lab_login
    grep -Fq 'dispatch validator denied for courier' "$work/log"
    grep -Fq 'dispatch validator allowed for dispatcher' "$work/log"
    grep -Fq 'dispatch validator allowed for courier' "$work/log"
fi
sql 'SELECT pg_switch_wal()'
await_sql 'SELECT failed_count > 0 AND archived_count > 0 FROM pg_stat_archiver'
segment=$(sql 'SELECT last_failed_wal FROM pg_stat_archiver')
grep -Fq "dispatch archive deferred $segment" "$work/log"
grep -Fq "dispatch archive copied $segment" "$work/log"
cmp "$cluster/pg_wal/$segment" "$cluster/dispatch/$segment"
pg_ctl -D "$cluster" -m fast -w stop
grep 'dispatch ' "$work/log"
for marker in 'worker rejected configuration' 'listener ready' 'listener stopped' 'archive closed'; do
    grep -Fq "dispatch $marker" "$work/log"
done
if [ "$lab_major" = 18 ]; then grep -Fq 'dispatch validator closed' "$work/log"; fi
echo "Verified $release modules."
