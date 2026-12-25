#!/bin/sh
set -eu
release=$1
lab_major=${release%%.*}
case "$2" in
    harbour)
        db=harbour
        owner=pilot
        rows=7
        ;;
    depot)
        db=depot
        owner=porter
        rows=19
        ;;
    *) exit 2 ;;
esac
. /fieldwork/cluster.sh
cd "$work"
export LC_ALL=C PATH="/fieldwork:$PATH"
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
[ "$(ecpg --version)" = "ecpg (PostgreSQL) $release" ]
echo "$release / $db / $owner / $rows rows"

# Require both a normal rejection and a diagnostic specific to the misuse.
ok() {
    printf "+ %s\n" "$*"
    "$@" > out 2>&1 || {
        cat out >&2
        exit 1
    }
    echo "ok $1"
}
reject() {
    pattern=$1
    shift
    printf -- "- %s\n" "$*"
    status=0
    "$@" > err 2>&1 || status=$?
    cat err
    [ "$status" -gt 0 ] && [ "$status" -lt 126 ] && grep -Eq "$pattern" err || exit 1
    echo "rejected $1 ($status)"
}

ok pg_config --version
grep -F "PostgreSQL $release" out
reject 'invalid argument|unrecognized option' pg_config --bindirx
echo 'int main(void) { EXEC SQL COMMIT; }' > order.pgc
ok ecpg order.pgc
grep -F ECPGtrans order.c
echo 'EXEC SQL SELECT FROM ;' > broken.pgc
reject 'syntax error' ecpg broken.pgc

ok postgres -D "$cluster" -C unix_socket_directories
grep -Fx "$work" out
reject 'unrecognized configuration parameter' postgres -D "$cluster" -C no_such_setting
ok pg_ctl status -D "$cluster"
reject 'does not exist' pg_ctl status -D absent
ok pg_isready -d postgres
grep -F 'accepting connections' out
reject 'no response' pg_isready -h "$work/absent"
[ "$status" = 2 ]
ok initdb --no-locale -A trust -D empty
reject 'not empty' initdb -D empty
echo "wal_level=logical
wal_log_hints=on
summarize_wal=on" >> "$cluster/postgresql.conf"
pg_ctl restart -D "$cluster" -l "$work/log" -w
verify_copy

ok createuser --no-login "$owner"
reject 'already exists' createuser "$owner"
ok createdb -O "$owner" "$db"
reject 'already exists' createdb "$db"
reject 'depend on it' dropuser "$owner"
[ "$(sql "SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname='$db'")" = "$owner" ]
psql -X -v ON_ERROR_STOP=1 -d "$db" -c "CREATE TABLE cargo(id int PRIMARY KEY);
INSERT INTO cargo SELECT generate_series(1,$rows); ALTER TABLE cargo CLUSTER ON cargo_pkey;
CREATE EXTENSION amcheck"
ok clusterdb -t cargo "$db"
reject 'does not exist' clusterdb -t absent "$db"
ok reindexdb -i cargo_pkey "$db"
reject 'does not exist' reindexdb -i absent "$db"
ok vacuumdb -z -t cargo "$db"
reject 'cannot be used|cannot use|incompatible' vacuumdb --full --analyze-only "$db"
ok pg_amcheck -t public.cargo "$db"
reject 'no matching|does not match|no relations|no heap tables' pg_amcheck -t public.absent "$db"
echo 'SELECT count(*) FROM cargo;' > count.sql
ok pgbench -n -t 2 -f count.sql "$db"
grep -F 'transactions actually processed: 2/2' out
reject 'must be in range' pgbench -n -t 0 -f count.sql "$db"

ok pg_dump -Fc -f cargo.dump "$db"
reject 'does not exist|no matching' pg_dump -t absent "$db"
ok pg_dumpall --roles-only -f roles.sql
grep -F "CREATE ROLE $owner;" roles.sql
reject 'cannot be used|cannot be specified|cannot be used together|at most one' pg_dumpall --roles-only --tablespaces-only
ok pg_restore -e -t cargo -d postgres cargo.dump
[ "$(sql 'SELECT count(*) FROM cargo')" = "$rows" ]
reject 'text format|valid archive' pg_restore -l roles.sql
verify_copy
ok dropdb "$db"
reject 'does not exist' dropdb "$db"
ok dropuser "$owner"
[ "$(sql "SELECT count(*) FROM pg_roles WHERE rolname='$owner'")" = 0 ]

ok pg_receivewal --create-slot -S hold
reject 'already exists' pg_receivewal --create-slot -S hold
pg_receivewal --drop-slot -S hold
ok pg_recvlogical -d postgres --create-slot -S decode -P pgoutput
reject 'already exists' pg_recvlogical -d postgres --create-slot -S decode -P pgoutput
pg_recvlogical -d postgres --drop-slot -S decode
[ "$(sql 'SELECT count(*) FROM pg_replication_slots')" = 0 ]
ok pg_basebackup -D base -c fast
reject 'not empty' pg_basebackup -D base -c fast
ok pg_verifybackup base
reject 'backup_manifest|manifest file' pg_verifybackup empty
sql "INSERT INTO cargo VALUES (100); CHECKPOINT"
pg_basebackup -D delta -c fast --incremental=base/backup_manifest
ok pg_combinebackup -o combined base delta
pg_verifybackup combined
reject 'not empty' pg_combinebackup -o combined base delta
ok pg_waldump -p base/pg_wal -n 1 "$(ls base/pg_wal | grep -E '^[0-9A-F]{24}$' | head -1)"
grep -F 'rmgr:' out
reject 'invalid WAL location|invalid WAL|invalid start' pg_waldump -p base/pg_wal -s invalid
await_sql 'SELECT EXISTS (SELECT FROM pg_available_wal_summaries())'
set -- "$cluster"/pg_wal/summaries/*.summary
ok pg_walsummary -q "$1"
reject 'could not open|No such file' pg_walsummary absent
mkdir archive
touch archive/000000010000000000000001
ok pg_archivecleanup -n archive 000000010000000000000002
grep -F 000000010000000000000001 out
[ -f archive/000000010000000000000001 ]
reject 'invalid file name|invalid filename' pg_archivecleanup -n archive invalid

# Only the duplicate can be started or modified. Keep the verified baseline.
pg_basebackup -D "$work/standby" -R -c fast
ok pg_createsubscriber -n -D "$work/standby" -P "host=$work user=postgres dbname=postgres" -d postgres -s "$work"
reject 'publisher|connection string' pg_createsubscriber -n -D "$work/standby"
verify_copy
[ "$(sql 'SELECT count(*) FROM cargo')" = "$((rows + 1))" ]
[ "$(sql 'SELECT count(*) FROM pg_replication_slots')" = 0 ]
pg_ctl stop -D "$cluster" -m fast -w
ok pg_controldata "$cluster"
grep -E 'Database cluster state: +shut down$' out
reject 'could not open' pg_controldata absent
initdb --no-locale --data-checksums -D checked > /dev/null
ok pg_checksums --check -D checked
reject 'could not open|does not exist' pg_checksums --check -D absent
cp -a "$cluster" twin
before=$(sha256sum twin/global/pg_control)
ok pg_resetwal -n -D twin
grep -F 'Current pg_control values' out
reject 'could not change directory|does not exist|No such file' pg_resetwal -n -D absent
[ "$(sha256sum twin/global/pg_control)" = "$before" ]
ok pg_rewind -n -D twin --source-pgdata="$cluster"
reject 'different systems' pg_rewind -n -D twin --source-pgdata=empty
bin=$(pg_config --bindir)
ok pg_upgrade --check -b "$bin" -B "$bin" -d "$cluster" -D "$work/empty" -s "$work"
reject 'does not exist|could not stat|could not open' pg_upgrade --check -b "$bin" -B "$bin" -d "$work/absent" -D "$work/empty"
pg_verifybackup base
pg_verifybackup combined
ok pg_test_timing -d 1
reject 'must be in range' pg_test_timing -d 0
ok pg_test_fsync -s 1 -f "$work/sync.tmp"
reject 'must be in range' pg_test_fsync -s 0 -f "$work/sync.tmp"
echo "Verified $release $db utilities."
