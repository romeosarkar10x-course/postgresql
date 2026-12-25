#!/bin/bash
# This drill creates cluster roles. Only run it on the disposable migration pair.
set -euo pipefail
if [[ ${MIGRATION_DRILL:-} != disposable ]]; then
    echo 'Selective migration requires MIGRATION_DRILL=disposable.' >&2
    exit 2
fi
rows=${DRILL_ROWS:-}
if [[ ! $rows =~ ^[1-9][0-9]{3,5}$ ]] || ((rows > 500000)); then
    echo 'Set DRILL_ROWS to an integer from 1000 through 500000.' >&2
    exit 2
fi

umask 077
export LC_ALL=C PGCONNECT_TIMEOUT=5
db=selective_shop
archive=/work/fulfillment.dump
# A fresh application login exercises the restored grants over a new connection.
export SELECTIVE_PASSWORD
read -r SELECTIVE_PASSWORD < /proc/sys/kernel/random/uuid

admin_sql() {
    local host=$1
    shift
    psql -XqAtw -h "$host" -d "$db" -v ON_ERROR_STOP=1 "$@"
}
reader_sql() {
    local host=$1
    shift
    PGPASSWORD="$SELECTIVE_PASSWORD" psql -XqAtw -h "$host" -d "$db" -U selective_reader \
        -v ON_ERROR_STOP=1 -v VERBOSITY=verbose "$@"
}
provision_roles() {
    admin_sql "$1" << 'SQL'
\getenv reader_password SELECTIVE_PASSWORD
CREATE ROLE selective_owner NOLOGIN;
CREATE ROLE selective_reader LOGIN PASSWORD :'reader_password';
REVOKE CONNECT ON DATABASE selective_shop FROM PUBLIC;
GRANT CONNECT ON DATABASE selective_shop TO selective_reader;
SQL
}
provision_reference() {
    # This independent catalog is managed separately on both servers.
    admin_sql "$1" << 'SQL'
CREATE SCHEMA reference;
CREATE TABLE reference.depots (id integer PRIMARY KEY, name text NOT NULL);
INSERT INTO reference.depots VALUES (1,'Harbor'),(2,'Hill');
GRANT USAGE ON SCHEMA reference TO selective_owner;
GRANT REFERENCES ON reference.depots TO selective_owner;
SQL
}
expect_missing() {
    local dependency=$1 pattern=$2
    # Schema-only preflights test the archive without copying the full payload for each retry.
    if pg_restore -w -h destination -d "$db" --schema-only --single-transaction --exit-on-error "$archive" 2> /work/selective-error; then
        echo "Unexpected success without $dependency" >&2
        exit 1
    fi
    if ! grep -Eq "$pattern" /work/selective-error; then
        echo "Unexpected restore failure while checking $dependency" >&2
        head -n 2 /work/selective-error >&2
        exit 1
    fi
    [[ $(admin_sql destination -c "SELECT to_regnamespace('fulfillment') IS NULL") == t ]]
    echo "Missing $dependency blocked restore. No partial schema remains."
}
expect_denied() {
    if reader_sql destination -c "$1" > /dev/null 2> /work/selective-denial; then
        echo 'Unexpected reader access.' >&2
        exit 1
    fi
    grep -q '42501' /work/selective-denial
}
fingerprint() {
    admin_sql "$1" -c 'COPY (SELECT * FROM fulfillment.parcels ORDER BY id) TO STDOUT' | sha256sum
}

echo 'Predict which prerequisites a schema-filtered archive leaves behind.'
for host in source destination; do
    createdb -w -h "$host" --maintenance-db=postgres "$db"
done
provision_roles source
provision_reference source
admin_sql source -v n="$rows" << 'SQL'
CREATE EXTENSION citext WITH SCHEMA public;
CREATE SCHEMA payroll;
CREATE TABLE payroll.salaries (employee integer PRIMARY KEY, amount integer);
INSERT INTO payroll.salaries VALUES (1,9100);
CREATE SCHEMA fulfillment AUTHORIZATION selective_owner;
SET ROLE selective_owner;
CREATE TABLE fulfillment.parcels (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    depot integer NOT NULL REFERENCES reference.depots,
    tracking public.citext NOT NULL UNIQUE,
    fee_cents integer NOT NULL CHECK (fee_cents >= 0),
    private_note text NOT NULL
);
INSERT INTO fulfillment.parcels (depot, tracking, fee_cents, private_note)
SELECT 1 + n%2, 'Parcel-' || n, 100 + n%700, 'internal-' || n FROM generate_series(1,:n) AS n;
GRANT USAGE ON SCHEMA fulfillment TO selective_reader;
GRANT SELECT (id,depot,tracking,fee_cents) ON fulfillment.parcels TO selective_reader;
SQL

pg_dump -w -h source -d "$db" -Fc -n fulfillment -f "$archive"
echo "Selected fulfillment with $rows parcels. Archive bytes $(wc -c < "$archive")."
expect_missing 'owner role' 'role "selective_owner" does not exist'
provision_roles destination
expect_missing 'citext type' 'type "(public\.)?citext" does not exist'
admin_sql destination -c 'CREATE EXTENSION citext WITH SCHEMA public'
expect_missing 'depot catalog' 'schema "reference" does not exist|relation "reference.depots" does not exist'
provision_reference destination
pg_restore -w -h destination -d "$db" --single-transaction --exit-on-error "$archive"
admin_sql destination -c 'ANALYZE fulfillment.parcels'

# Check the private fields, identity state, owners and validated external reference as administrator.
source_digest=$(fingerprint source)
target_digest=$(fingerprint destination)
[[ $source_digest == "$target_digest" ]]
[[ $(
    admin_sql destination -v n="$rows" << 'SQL'
SELECT to_regnamespace('payroll') IS NULL
    AND (SELECT pg_get_userbyid(nspowner)='selective_owner' FROM pg_namespace WHERE nspname='fulfillment')
    AND (SELECT pg_get_userbyid(relowner)='selective_owner' FROM pg_class WHERE oid='fulfillment.parcels'::regclass)
    AND EXISTS (SELECT FROM pg_constraint WHERE conrelid='fulfillment.parcels'::regclass
        AND confrelid='reference.depots'::regclass AND contype='f' AND convalidated)
    AND (SELECT last_value=:n AND is_called FROM fulfillment.parcels_id_seq);
SQL
) == t ]]
echo 'All parcel fields match. Owner, sequence and foreign key verified. Payroll excluded.'

report="SELECT count(id),sum(fee_cents),count(id) FILTER (WHERE tracking='PARCEL-1') FROM fulfillment.parcels"
before=$(reader_sql source -c "$report")
after=$(reader_sql destination -c "$report")
[[ $before == "$after" && $after == "$rows|"*'|1' ]]
expect_denied 'SELECT private_note FROM fulfillment.parcels LIMIT 1'
expect_denied 'UPDATE fulfillment.parcels SET fee_cents=0 WHERE id=1'
expect_denied 'SELECT * FROM reference.depots'
echo "Reader checks passed (rows|fee cents|case-insensitive match) $after. Three denials returned SQLSTATE 42501."
