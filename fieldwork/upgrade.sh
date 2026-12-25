#!/bin/bash
# Run with ./fieldwork/run.sh upgrade in the isolated Compose project.
set -euo pipefail
[[ ${MIGRATION_DRILL:-} == disposable ]] || exit 2
if ! [[ ${DRILL_ROWS:-} =~ ^[1-9][0-9]{3,5}$ ]] || ((DRILL_ROWS > 500000)); then
    echo 'Choose DRILL_ROWS from 1000 to 500000.' >&2
    exit 2
fi

sql() {
    psql -XqAtw -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -h "$1" -d "$2" "${@:3}"
}
app() {
    sql "$1" shop -U stock_app "${@:2}"
}
snapshot() {
    sql "$1" "$2" -c 'COPY (SELECT * FROM stock ORDER BY sku) TO STDOUT'
}
for host in source destination; do
    createdb -w -h "$host" shop
    sql "$host" shop << 'SQL'
\getenv pass PGPASSWORD
CREATE ROLE stock_app LOGIN PASSWORD :'pass';
SQL
done
createdb -w -h source fixture
sql source fixture -v rows="$DRILL_ROWS" << 'SQL'
CREATE TABLE stock (sku integer PRIMARY KEY, shop_id integer NOT NULL, units integer NOT NULL CHECK (units >= 0));
INSERT INTO stock SELECT n, n % 100, 10 FROM generate_series(1,:rows) n;
CREATE INDEX shop_stock ON stock (shop_id, sku DESC);
GRANT SELECT, UPDATE (units) ON stock TO stock_app;
SQL
snapshot source fixture > baseline
pg_dump -w -h source -d fixture -Fc -f backup.dump
pg_restore -w -h source -d shop --single-transaction backup.dump
snapshot source shop > restored
cmp baseline restored

# Only the restored 17 database feeds the logical upgrade.
pg_dump -w -h source -d shop -Fc -f upgrade.dump
pg_restore -w -h destination -d shop --single-transaction upgrade.dump
lookup='SELECT sku, units FROM stock WHERE shop_id=1 ORDER BY sku DESC LIMIT 5'
reserve() {
    app "$1" -c 'UPDATE stock SET units=units-1 WHERE sku=1 AND units>0 RETURNING units'
}
for host in source destination; do
    major=$(sql "$host" shop -c "SELECT current_setting('server_version_num')::int / 10000")
    [[ "$host:$major" == source:17 || "$host:$major" == destination:18 ]]
    sql "$host" shop -c 'ANALYZE stock'
    echo "PostgreSQL $major, $DRILL_ROWS items, highest five SKUs for shop 1"
    app "$host" -c "EXPLAIN (ANALYZE, BUFFERS, TIMING OFF) $lookup"
    app "$host" -c "$lookup" > "$host.read"
    app "$host" << 'SQL' > "$host.write"
BEGIN;
UPDATE stock SET units=units-1 WHERE sku=1 AND units>0 RETURNING units;
ROLLBACK;
SELECT units FROM stock WHERE sku=1;
SQL
    snapshot "$host" shop > actual
    cmp baseline actual
done
cmp source.read destination.read
cmp source.write destination.write
[[ $(wc -l < source.read) == 5 && $(cat source.write) == $'9\n10' ]]
echo 'Both versions returned these rows and reserved one unit before rollback (10 → 9 → 10).'
cat source.read

# Inject a permission regression before accepting any live orders.
sql destination shop -c 'REVOKE UPDATE (units) ON stock FROM stock_app'
app destination -c "$lookup" > candidate.read
cmp source.read candidate.read
if reserve destination 2> denial; then
    echo 'Unexpected candidate write' >&2
    exit 1
fi
grep -q '42501.*permission denied for table stock' denial
echo 'Promotion blocked. Reads match but reservation failed with SQLSTATE 42501.'
[[ $(reserve source) == 9 ]]
[[ $(app source -c 'SELECT units FROM stock WHERE sku=1') == 9 ]]
snapshot destination shop > actual
cmp baseline actual
echo 'Fallback verified. A fresh connection saw 9 units on PostgreSQL 17. PostgreSQL 18 still matches the backup.'
