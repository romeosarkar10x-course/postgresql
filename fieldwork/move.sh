#!/bin/bash
# Run inside the isolated PostgreSQL 18 client via ./fieldwork/run.sh move.
set -euo pipefail
[[ ${MIGRATION_DRILL:-} == disposable ]] || exit 2
if ! [[ $DRILL_ROWS =~ ^[1-9][0-9]{3,5}$ ]] || ((DRILL_ROWS > 500000)); then
    echo "Choose DRILL_ROWS from 1000 to 500000." >&2
    exit 2
fi
case "$DRILL_FIRST" in
    serial) trials=(serial parallel) ;;
    parallel) trials=(parallel serial) ;;
    *)
        echo "Choose serial or parallel for DRILL_FIRST." >&2
        exit 2
        ;;
esac
sql() {
    psql -XqAt -v ON_ERROR_STOP=1 -h "$1" -d "$2" "${@:3}"
}
for host in source destination; do
    echo "$host PostgreSQL $(sql "$host" postgres -c 'SHOW server_version')"
done
createdb -h source market
sql source market -v rows="$DRILL_ROWS" << 'SQL'
CREATE TABLE merchants (id integer PRIMARY KEY, name text NOT NULL);
INSERT INTO merchants SELECT n, 'Shop ' || n FROM generate_series(1,100) n;
CREATE TABLE receipts (
    id integer PRIMARY KEY,
    merchant integer NOT NULL REFERENCES merchants,
    cents integer NOT NULL CHECK (cents > 0),
    memo text NOT NULL
) PARTITION BY HASH (id);
SELECT format('CREATE TABLE receipts_%s PARTITION OF receipts FOR VALUES WITH (modulus 8, remainder %s)', n,n)
FROM generate_series(0,7) n \gexec
INSERT INTO receipts
SELECT n, 1 + n % 100, 1 + n % 7000, md5(n::text) FROM generate_series(1,:rows) n;
CREATE INDEX merchant_receipts ON receipts (merchant, cents);
ANALYZE;
SQL
snapshot() {
    sql "$1" "$2" << 'SQL'
COPY (SELECT * FROM merchants ORDER BY id) TO STDOUT;
COPY (SELECT * FROM receipts ORDER BY id) TO STDOUT;
COPY (SELECT m.name, count(*), sum(cents) FROM merchants m JOIN receipts r ON m.id=r.merchant
      GROUP BY m.name ORDER BY m.name) TO STDOUT;
SQL
}
now_ms() {
    date +%s%3N
}
snapshot source market > baseline
[[ $(sql source market -c 'SELECT count(*) FROM receipts') == "$DRILL_ROWS" ]]
echo "$DRILL_ROWS receipts, 100 merchants, 8 receipt partitions"
echo "source_bytes=$(sql source market -c 'SELECT pg_database_size(current_database())')"
for trial in "${trials[@]}"; do
    jobs=1
    if [[ $trial == parallel ]]; then jobs=4; fi
    createdb -h destination "$trial"
    # Only this client connects. Each command opens a fresh connection after the freeze.
    start=$(now_ms)
    sql source postgres -c 'ALTER DATABASE market SET default_transaction_read_only = on'
    [[ $(sql source market -c 'SHOW transaction_read_only') == on ]]
    frozen=$(now_ms)
    pg_dump -h source -d market -Fd -j "$jobs" -f "$trial.dir"
    dumped=$(now_ms)
    pg_restore -h destination -d "$trial" --exit-on-error -j "$jobs" "$trial.dir"
    restored=$(now_ms)
    snapshot destination "$trial" > actual
    cmp baseline actual
    snapshot source market > actual
    cmp baseline actual
    sql source postgres -c 'ALTER DATABASE market RESET default_transaction_read_only'
    [[ $(sql source market -c 'SHOW transaction_read_only') == off ]]
    reopened=$(now_ms)
    archive=$(du -s -B1 "$trial.dir" | cut -f1)
    target=$(sql destination "$trial" -c 'SELECT pg_database_size(current_database())')
    end=$(now_ms)
    echo "$trial jobs=$jobs dump_ms=$((dumped - frozen)) restore_ms=$((restored - dumped)) downtime_ms=$((reopened - start)) elapsed_ms=$((end - start)) archive_bytes=$archive target_bytes=$target rows_and_totals=verified"
    rm -r "$trial.dir"
done
bash /fieldwork/selective.sh
