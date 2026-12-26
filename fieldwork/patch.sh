#!/bin/bash
set -euo pipefail
target=$1
policy=$2
[[ $(id -un) == postgres && $(ls /sys/class/net) == lo ]]
awk '$2 == "/" && $4 ~ /^ro,/ { root=1 }
     $2 == "/tmp" && $3 == "tmpfs" { scratch=1 }
     END { exit !(root && scratch) }' /proc/self/mounts
work=$(mktemp -d /tmp/patch.XXXXXXXX)
cd "$work"
export PGHOST="$work" PGDATABASE=postgres PGUSER=postgres
old=/usr/lib/postgresql/17/bin
new=/usr/lib/postgresql/18/bin
before=170012
after=180007
if [[ $target == 17.12 ]]; then
    dpkg-deb -x /previous.deb /previous
    new=$old
    old=/previous/usr/lib/postgresql/17/bin
    before=170011
    after=170012
fi
sql() { psql -XqAtw -v ON_ERROR_STOP=1 -v VERBOSITY=verbose "$@"; }
initialize() {
    "$1/initdb" --no-locale --data-checksums -A trust -D "$2" > /dev/null
    echo "listen_addresses = ''" >> "$2/postgresql.conf"
    echo "unix_socket_directories = '$work'" >> "$2/postgresql.conf"
}
start() {
    "$1/pg_ctl" -D "$2" -l "$2.log" -w start > /dev/null || {
        cat "$2.log"
        exit 1
    }
    [[ $(sql -c 'SHOW data_directory') == "$work/$2" ]]
    [[ $(sql -c 'SHOW server_version_num') == "$3" ]]
    echo "directory=$2 version=$3"
}
stop() { "$1/pg_ctl" -D "$2" -m fast -w stop > /dev/null; }
snapshot() { sql -c 'COPY (SELECT * FROM stock ORDER BY id) TO STDOUT; COPY sales TO STDOUT'; }
probe() {
    snapshot > actual
    cmp baseline actual
    sql -c 'ANALYZE stock'
    if [[ $1 == 180007 ]]; then
        if sql -c 'SELECT parent FROM pg_backend_memory_contexts' 2> obsolete; then exit 1; fi
        grep -q '42703.*parent' obsolete
        [[ $(sql -c 'SELECT count(*)>0 FROM pg_backend_memory_contexts WHERE cardinality(path)>1') == t ]]
        sql -c 'ALTER TABLE stock ADD COLUMN live bigint GENERATED ALWAYS AS (units*price) VIRTUAL'
        echo 'monitor=path obsolete=42703'
    else
        [[ $(sql -c 'SELECT count(*)>0 FROM pg_backend_memory_contexts WHERE parent IS NOT NULL') == t ]]
        if sql -c 'ALTER TABLE stock ADD COLUMN live bigint GENERATED ALWAYS AS (units*price) VIRTUAL' 2> unsupported; then exit 1; fi
        grep -q '42601.*VIRTUAL' unsupported
        echo 'monitor=parent virtual=42601'
    fi
    LD_LIBRARY_PATH=/runtime /node /patch.cjs "$1" "$2"
    if [[ $1 == 180007 ]]; then sql -c 'ALTER TABLE stock DROP COLUMN live'; fi
    snapshot > actual
    cmp baseline actual
}
initialize "$old" fixture
start "$old" fixture "$before"
sql << 'SQL'
CREATE ROLE clerk LOGIN;
CREATE TABLE stock(id integer PRIMARY KEY, units integer, price bigint,
    total bigint GENERATED ALWAYS AS (units*price) STORED);
INSERT INTO stock SELECT i, 10, 9007199254740993 FROM generate_series(1,20000) i;
CREATE TABLE sales(item integer REFERENCES stock ON DELETE RESTRICT);
INSERT INTO sales VALUES (1);
GRANT SELECT, DELETE, UPDATE(units) ON stock TO clerk;
SQL
snapshot > baseline
pg_basebackup -c fast -D backup -X stream
/usr/lib/postgresql/17/bin/pg_verifybackup backup
stop "$old" fixture
cp -a backup restored
start "$old" restored "$before"
probe "$before" accept
stop "$old" restored

if [[ $target == 17.12 ]]; then
    candidate=restored
else
    candidate=upgraded
    initialize "$new" upgraded
    upgrade=("$new/pg_upgrade" --copy -b "$old" -B "$new" -d "$work/restored" -D "$work/upgraded")
    "${upgrade[@]}" --check
    "${upgrade[@]}"
fi
start "$new" "$candidate" "$after"
sql -c 'REINDEX TABLE stock'
if [[ $policy == deny ]]; then sql -c 'REVOKE UPDATE(units) ON stock FROM clerk'; fi
probe "$after" "$policy"
stop "$new" "$candidate"
if [[ $policy == deny ]]; then
    cp -a backup fallback
    start "$old" fallback "$before"
    snapshot > actual
    cmp baseline actual
    sql -c "ANALYZE stock"
    LD_LIBRARY_PATH=/runtime /node /patch.cjs "$before" fallback
    stop "$old" fallback
fi
echo "Verified target=$target policy=$policy"
