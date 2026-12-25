#!/bin/sh
# Only run inside the disposable offline runner.
set -eu
release=$1
locale=$2
encoding=$3
checksums=$4
[ "$(id -un)" = postgres ] && [ "$PG_MAJOR" = "${release%%.*}" ] || exit 1
awk '$2 == "/" && $4 ~ /^ro,/ { root=1 }
     $2 == "/tmp" && $3 == "tmpfs" { scratch=1 }
     END { exit !(root && scratch) }' /proc/self/mounts || {
    echo 'Expected read-only root and temporary /tmp mount.' >&2
    exit 1
}
[ "$(ls /sys/class/net)" = lo ] || exit 1
work=$(mktemp -d /tmp/ledger.XXXXXXXX)
export PGHOST="$work" PGDATABASE=postgres PGUSER=postgres PGCLIENTENCODING=UTF8 LC_ALL=C
cluster=$work/data
cleanup() {
    if [ -f "$cluster/postmaster.pid" ]; then
        pg_ctl -D "$cluster" -m immediate -w stop > /dev/null 2>&1 || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

case "$locale/$encoding/$checksums" in
    C.utf8/UTF8/on)
        target=harbour
        cafe_bytes=5
        fixture='1,café
2,茶'
        expected=$fixture
        ;;
    C/LATIN1/off)
        target=depot
        cafe_bytes=4
        fixture='item,id
crème,8
café,3
piñata,5'
        expected='3,café
5,piñata
8,crème'
        ;;
    *)
        echo 'Settings do not match either brief.' >&2
        exit 1
        ;;
esac
printf '%s\n' "$fixture" > /tmp/cargo.csv
set -- --locale="$locale" --encoding="$encoding"
case "$checksums/$PG_MAJOR" in
    on/*) set -- "$@" --data-checksums ;;
    off/18) set -- "$@" --no-data-checksums ;;
esac
echo "initdb $*"
initdb -D "$cluster" -A trust "$@" > /dev/null
echo "listen_addresses = ''" >> "$cluster/postgresql.conf"
echo "unix_socket_directories = '$work'" >> "$cluster/postgresql.conf"
sql() { psql -XAtq -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
start() {
    pg_ctl -D "$cluster" -l "$work/log" -w start > /dev/null
    [ "$(sql postgres "SELECT current_setting('data_directory'), inet_server_addr() IS NULL,
        split_part(current_setting('server_version'),' ',1)")" = "$cluster|t|$release" ]
    settings=$(sql postgres "SELECT datcollate,datctype,current_setting('server_encoding'),
        current_setting('data_checksums') FROM pg_database WHERE datname=current_database()")
    echo "PostgreSQL $release: collate|ctype|encoding|checksums = $settings"
    [ "$settings" = "$locale|$locale|$encoding|$checksums" ]
}
stop() {
    pg_ctl -D "$cluster" -m fast -w stop > /dev/null
    [ ! -e "$cluster/postmaster.pid" ]
    pg_controldata "$cluster" | grep -E '^Database cluster state: +shut down$'
}
start
sql postgres 'CREATE DATABASE manifest'
sql manifest 'CREATE TABLE cargo(id int PRIMARY KEY, item text NOT NULL)'
# A non-pristine template cannot be cloned with a different encoding.
other=UTF8
if [ "$encoding" = UTF8 ]; then other=LATIN1; fi
status=0
psql -X -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "CREATE DATABASE bad_copy TEMPLATE manifest ENCODING '$other' LC_COLLATE 'C' LC_CTYPE 'C'" > "$work/error" 2>&1 || status=$?
echo "Expected failed clone (psql exit $status)"
grep '^ERROR:' "$work/error"
[ "$status" = 1 ]
grep -q '22023:.*encoding.*template' "$work/error"
[ "$(sql postgres "SELECT count(*) FROM pg_database WHERE datname='bad_copy'")" = 0 ]

# Each template carries a distinct marker that a blank database lacks.
sql manifest "CREATE TABLE origin AS SELECT gen_random_uuid() AS stamp"
stamp=$(sql manifest 'SELECT stamp FROM origin')
psql -X -v ON_ERROR_STOP=1 -f /answer.sql
verify() {
    [ "$(sql "$target" 'SELECT stamp FROM origin')" = "$stamp" ] || {
        echo 'Clone is missing the template marker.' >&2
        exit 1
    }
    [ "$(sql manifest 'SELECT stamp FROM origin')" = "$stamp" ]
    [ "$(sql manifest 'SELECT count(*) FROM cargo')" = 0 ] || {
        echo 'Template cargo must remain empty.' >&2
        exit 1
    }
    rows=$(sql "$target" 'COPY (SELECT * FROM cargo ORDER BY id) TO STDOUT WITH CSV')
    echo "$target cargo:"
    echo "$rows"
    [ "$rows" = "$expected" ] || {
        echo 'Cargo differs from the fixture.' >&2
        exit 1
    }
    bytes=$(sql "$target" "SELECT octet_length(item) FROM cargo WHERE item='café'")
    echo "Server bytes for café: $bytes"
    [ "$bytes" = "$cafe_bytes" ]
}
verify
stop
start
verify
stop
echo "Verified $release $target before and after restart. Template unchanged."
