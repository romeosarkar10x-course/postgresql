#!/bin/sh
set -eu
release=$1
lab_major=${release%.*}
bytes=$(($2 * 1024))
export PATH=/opt/course/bin:/usr/bin:/bin LD_LIBRARY_PATH=/opt/course/lib
for tool in postgres psql initdb pg_ctl pg_config pg_controldata; do
    [ "$(command -v "$tool")" = "/opt/course/bin/$tool" ] || exit 1
    version=$("$tool" --version)
    echo "$version"
    expected="$tool (PostgreSQL) $release-course"
    if [ "$tool" = pg_config ]; then expected="PostgreSQL $release-course"; fi
    [ "$version" = "$expected" ] || {
        echo 'Unexpected staged version' >&2
        exit 1
    }
done
pg_config --configure
ldd /opt/course/bin/psql | grep -F "libpq.so.5 => /opt/course/lib/libpq.so.5 "
[ "$(pg_config --bindir)" = /opt/course/bin ]
. /fieldwork/cluster.sh
observed=$(sql "SELECT current_setting('server_version'), current_setting('block_size')")
echo "Running $observed"
[ "$observed" = "$release-course|$bytes" ] || {
    echo "Expected $release-course with $bytes byte blocks" >&2
    exit 1
}
sql 'CREATE TABLE loads(id int PRIMARY KEY, units int NOT NULL);
     INSERT INTO loads VALUES (7,11), (8,13)'
pg_ctl -D "$cluster" -m fast -w restart -l "$work/log"
verify_copy
[ "$(sql 'SELECT count(*),sum(units) FROM loads')" = '2|24' ]
pg_ctl -D "$cluster" -m fast -w stop
LC_ALL=C pg_controldata "$cluster" > "$work/state"
grep '^Database cluster state: .*shut down$' "$work/state"
grep "^Database block size: .*$bytes$" "$work/state"
echo "Verified $observed with 2 loads and 24 units after restart"
