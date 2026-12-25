#!/bin/bash
# ./fieldwork/run.sh compare supplies both server versions in one disposable container.
set -euo pipefail
rows=${DRILL_ROWS:-100000}
if ! [[ $rows =~ ^[1-9][0-9]{3,5}$ ]] || ((rows > 500000)); then
    echo 'Choose DRILL_ROWS from 1000 to 500000.' >&2
    exit 2
fi
[ "$(id -un)" = postgres ] && [ "$(ls /sys/class/net)" = lo ] || exit 1
awk '$2 == "/" && $4 ~ /^ro,/ { root=1 }
     $2 == "/tmp" && $3 == "tmpfs" { scratch=1 }
     END { exit !(root && scratch) }' /proc/self/mounts || exit 1
work=$(mktemp -d /tmp/compare.XXXXXXXX)
cd "$work"
export PGHOST="$work" PGDATABASE=postgres PGUSER=postgres
old=/usr/lib/postgresql/17/bin
new=/usr/lib/postgresql/18/bin
[[ $("$old/postgres" -V) == "postgres (PostgreSQL) 17.12 "* ]]
[[ $("$new/postgres" -V) == "postgres (PostgreSQL) 18.7 "* ]]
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
    [[ $(sql -c 'SELECT inet_server_addr() IS NULL') == t ]]
}
stop() {
    "$1/pg_ctl" -D "$2" -m fast -w stop > /dev/null
}
sql() {
    "$new/psql" -XqAtw -v ON_ERROR_STOP=1 "$@"
}
snapshot() {
    sql -c 'COPY (SELECT * FROM stock ORDER BY sku) TO STDOUT'
}
lookup="SELECT sku, tags->'aisle', units FROM stock WHERE shop=1 ORDER BY sku DESC LIMIT 5"
inspect() {
    [[ $(sql -c "SELECT current_setting('server_version_num')::int / 10000") == "$2" ]]
    [[ $(sql -c "SELECT extversion FROM pg_extension WHERE extname='hstore'") == "$version" ]]
    snapshot > actual
    cmp baseline actual
    sql -c 'ANALYZE stock'
    [[ $(sql -c "SELECT count(*) FROM pg_stats WHERE schemaname='public' AND tablename='stock' AND attname='shop' AND n_distinct<>0") == 1 ]]
    echo "$1 on PostgreSQL $2, $rows rows, hstore $version"
    sql -c "EXPLAIN (ANALYZE, BUFFERS, TIMING OFF) $lookup"
    sql -c "$lookup" > result
    cmp expected result
}

initialize "$old" fixture
start "$old" fixture
sql -v rows="$rows" << 'SQL'
CREATE EXTENSION hstore;
CREATE TABLE stock (sku integer PRIMARY KEY, shop integer NOT NULL, tags hstore, units integer CHECK (units >= 0));
INSERT INTO stock SELECT i, i % 100, hstore('aisle', (i % 7)::text), 10 FROM generate_series(1,:rows) i;
CREATE INDEX shop_stock ON stock (shop, sku DESC);
SQL
version=$(sql -c "SELECT extversion FROM pg_extension WHERE extname='hstore'")
snapshot > baseline
sql -c "$lookup" > expected
[[ $(wc -l < expected) == 5 ]]
"$new/pg_dump" -Fc -f fixture.dump postgres
stop "$old" fixture

initialize "$old" restored
start "$old" restored
"$new/pg_restore" -1 -d postgres fixture.dump
inspect restored 17
"$new/pg_dump" -Fc -f logical.dump postgres
stop "$old" restored

initialize "$new" logical
start "$new" logical
available=$(sql -c "SELECT default_version FROM pg_available_extensions WHERE name='hstore'")
echo "hstore installed on 17: $version, default on 18: $available"
[[ -n $version && $version == "$available" ]]
"$new/pg_restore" -1 -d postgres logical.dump
inspect logical 18
[[ $(sql -c 'UPDATE stock SET units=8 WHERE sku=1 RETURNING units') == 8 ]]
stop "$new" logical

initialize "$new" upgraded
upgrade=("$new/pg_upgrade" --copy -b "$old" -B "$new" -d "$work/restored" -D "$work/upgraded")
"${upgrade[@]}" --check
"${upgrade[@]}"
start "$new" upgraded
inspect upgraded 18
[[ $(sql -c 'UPDATE stock SET units=7 WHERE sku=1 RETURNING units') == 7 ]]
stop "$new" upgraded

# Discard candidate-only probes. No customer writes have been admitted.
start "$old" restored
snapshot > actual
cmp baseline actual
[[ $(sql -c 'UPDATE stock SET units=units-1 WHERE sku=1 RETURNING units') == 9 ]]
[[ $(sql -c "SELECT units FROM stock WHERE sku=1 AND tags->'aisle'='1'") == 9 ]]
stop "$old" restored
echo 'Rollback verified on 17. Original rows intact, fresh session sees 9 units.'
