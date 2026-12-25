#!/bin/bash
# Run via ./fieldwork/run.sh transfer. Only the disposable pair has these roles and databases.
set -euo pipefail
[[ ${MIGRATION_DRILL:-} == disposable ]] || exit 2
if ! [[ ${DRILL_ROWS:-} =~ ^[1-9][0-9]{3,5}$ ]] || ((DRILL_ROWS > 500000)); then
    echo 'Choose DRILL_ROWS from 1000 to 500000.' >&2
    exit 2
fi
export LC_ALL=C
sql() {
    local host=$1
    shift
    psql -XqAtw -v ON_ERROR_STOP=1 -h "$host" -d checkout "$@"
}
for host in source destination; do
    createdb -w -h "$host" checkout
    sql "$host" << 'SQL'
\getenv pass PGPASSWORD
CREATE ROLE checkout_app LOGIN PASSWORD :'pass';
SQL
    echo "$host PostgreSQL $(sql "$host" -c 'SHOW server_version')"
done
sql source -v rows="$DRILL_ROWS" << 'SQL'
CREATE TABLE orders (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_key text UNIQUE NOT NULL,
    cents integer NOT NULL CHECK (cents > 0)
);
INSERT INTO orders (request_key,cents)
SELECT 'initial-' || n, 1 + n % 7000 FROM generate_series(1,:rows) n;
GRANT SELECT, INSERT ON orders TO checkout_app;
GRANT USAGE ON SEQUENCE orders_id_seq TO checkout_app;
SQL

# The single application client is paused. Capture all rows and the next-ID state before injecting faults.
snapshot() {
    sql "$1" -c 'COPY (SELECT * FROM orders ORDER BY id) TO STDOUT' \
        -c 'SELECT last_value,is_called FROM orders_id_seq'
}
snapshot source > baseline
pg_dump -w -h source -d checkout -Fc --no-acl -f checkout.dump
pg_restore -w -h destination -d checkout --schema-only --single-transaction checkout.dump
sql destination << 'SQL'
CREATE ROLE checkout_loader NOLOGIN;
GRANT SELECT ON orders TO checkout_app;
SQL
restore_data() {
    PGAPPNAME=checkout_transfer pg_restore -w -h destination -d checkout --role=checkout_loader \
        --data-only --single-transaction --exit-on-error checkout.dump
}
assert_empty() {
    [[ $(sql destination -c 'SELECT count(*) FROM orders') == 0 ]]
    [[ $(sql destination -c 'SELECT is_called FROM orders_id_seq') == f ]]
    snapshot source > current
    cmp baseline current
}

if restore_data 2> permission.log; then
    echo 'Unexpected restore success without INSERT.' >&2
    exit 1
fi
grep -Fq 'permission denied for table orders' permission.log
echo 'Expected failure confirmed. The loader cannot insert into orders.'
assert_empty
echo 'No rows committed. Grant only INSERT and sequence UPDATE for the data restore.'

# Pause one specific row mid-COPY so even a fast machine reliably reaches the failure point.
sql destination -v rows="$DRILL_ROWS" << 'SQL'
GRANT INSERT ON orders TO checkout_loader;
GRANT UPDATE ON SEQUENCE orders_id_seq TO checkout_loader;
CREATE FUNCTION pause_copy() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM pg_sleep(60);
    RETURN NEW;
END
$$;
CREATE TRIGGER pause_copy BEFORE INSERT ON orders FOR EACH ROW
WHEN (NEW.id = :rows / 2) EXECUTE FUNCTION pause_copy();
SQL
restore_data 2> interrupted.log &
restore_pid=$!
paused=''
for ((attempt = 0; attempt < 100; attempt++)); do
    paused=$(sql destination -c "SELECT pid FROM pg_stat_activity
        WHERE datname=current_database() AND application_name='checkout_transfer'
        AND wait_event='PgSleep' AND query LIKE 'COPY %'")
    if [[ -n $paused ]]; then break; fi
    if ! kill -0 "$restore_pid" 2> /dev/null; then break; fi
    sleep 0.05
done
if ! [[ $paused =~ ^[0-9]+$ ]]; then
    cat interrupted.log >&2
    echo 'The restore never reached the COPY pause.' >&2
    exit 1
fi
[[ $(sql destination -c "SELECT pg_terminate_backend($paused,5000)") == t ]]
if wait "$restore_pid"; then
    echo 'Interrupted restore unexpectedly succeeded.' >&2
    exit 1
fi
assert_empty
echo "Terminated destination COPY backend $paused at order $((DRILL_ROWS / 2)). Zero committed rows. Source unchanged."
sql destination -c 'DROP TRIGGER pause_copy ON orders; DROP FUNCTION pause_copy()'
restore_data
sql destination -c 'REVOKE INSERT ON orders FROM checkout_loader; REVOKE UPDATE ON SEQUENCE orders_id_seq FROM checkout_loader; DROP ROLE checkout_loader'
for host in source destination; do
    snapshot "$host" > current
    cmp baseline current
    sql "$host" -U checkout_app -c 'SELECT count(*),sum(cents),max(id) FROM orders' > "$host.read"
done
cmp source.read destination.read
echo "Retry verified all rows and identity state. App reads agree (count|cents|max id) $(cat source.read)."
bash /fieldwork/fallback.sh
