#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
sql 'CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk'

for package in /packages/*.deb; do dpkg-deb -x "$package" /pool/pkg; done
pooler() { LD_LIBRARY_PATH=/pool/pkg/usr/lib/x86_64-linux-gnu /pool/pkg/usr/sbin/pgbouncer "$@"; }
pooler -V | grep -Fx 'PgBouncer 1.24.1'
echo '"clerk" ""' > "$work/users"
{
    echo '[databases]'
    for mode in session transaction statement; do
        echo "$mode = host=$work dbname=postgres pool_mode=$mode"
    done
    cat << EOF
[pgbouncer]
listen_addr =
listen_port = 6432
unix_socket_dir = $work
auth_type = trust
auth_file = $work/users
default_pool_size = 1
max_prepared_statements = 8
server_reset_query = DISCARD ALL
server_reset_query_always = 0
EOF
} > "$work/pool.ini"
LD_LIBRARY_PATH=/pool/pkg/usr/lib/x86_64-linux-gnu /pool/pkg/usr/sbin/pgbouncer "$work/pool.ini" > "$work/pool.log" 2>&1 &
pid=$!
stop_pool() {
    kill -INT "$pid" 2> /dev/null || true
    wait "$pid" || cat "$work/pool.log"
    cleanup
}
trap stop_pool EXIT
for attempt in $(seq 1 100); do
    if [ -S "$work/.s.PGSQL.6432" ]; then break; fi
    kill -0 "$pid" || exit 1
    sleep .05
done
LD_LIBRARY_PATH=/runtime /node /pooling.cjs "$site" || {
    cat "$work/pool.log"
    exit 1
}
echo "Verified $release $site pooling."
