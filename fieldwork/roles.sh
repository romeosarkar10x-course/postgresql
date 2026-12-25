#!/bin/sh
# Only run through the isolated single-container runner.
set -eu
release=$1
schema=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$schema" in
    harbour) write=INSERT ;;
    depot) write=INSERT,UPDATE ;;
    *) exit 2 ;;
esac
client() {
    psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -U "$1" -c "$2"
}
expect() {
    echo "$1 $2"
    [ "$2" = "$3" ] || {
        echo "Expected $3" >&2
        exit 1
    }
}
deny() {
    status=0
    client "$1" "$2" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -q "ERROR:  42501: .*$3" "$work/error"; then
        echo "Expected 42501 for $1: $2" >&2
        cat "$work/error" >&2
        exit 1
    fi
    echo "$1 denied 42501 $3"
}
expect release "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" "$release"
sql "CREATE ROLE custodian;
    CREATE ROLE deployer LOGIN;
    CREATE ROLE reader LOGIN;
    CREATE ROLE writer LOGIN;
    CREATE ROLE operator LOGIN;
    ALTER ROLE writer SET log_statement = 'all';
    ALTER ROLE writer SET log_parameter_max_length_on_error = -1;
    CREATE SCHEMA $schema AUTHORIZATION custodian;
    CREATE SCHEMA other AUTHORIZATION custodian;
    CREATE TABLE public.parcels (tenant name, qty int);
    GRANT SELECT ON public.parcels TO PUBLIC;
    SET ROLE custodian;
    CREATE TABLE $schema.parcels (tenant name NOT NULL, qty int NOT NULL);
    INSERT INTO $schema.parcels VALUES ('reader',11), ('writer',22), ('third',33);"
echo "Before grants"
deny reader "SELECT * FROM $schema.parcels" 'permission denied'
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
expect 'restricted roles' "$(sql "SELECT count(*) FROM pg_roles
    WHERE rolname IN ('custodian','deployer','reader','writer','operator')
    AND rolcanlogin = (rolname <> 'custodian')
    AND NOT (rolsuper OR rolcreaterole OR rolcreatedb OR rolreplication OR rolbypassrls)")" 5
expect 'member|role|inherit|set|admin' "$(sql "SELECT member::regrole,roleid::regrole,inherit_option,set_option,admin_option
    FROM pg_auth_members WHERE member::regrole::text IN ('custodian','deployer','reader','writer','operator')
    ORDER BY member::regrole::text")" 'deployer|custodian|f|t|f
operator|pg_monitor|t|f|f
writer|reader|t|f|f'
deny writer 'SET ROLE reader' 'permission denied'
deny deployer "CREATE TABLE $schema.early(i int)" 'permission denied'
deny operator "SELECT * FROM $schema.parcels" 'permission denied'
expect 'monitor' "$(client operator "SELECT pg_has_role('pg_monitor','USAGE')")" t
expect 'owner bypass' "$(client deployer "SET ROLE custodian;
    SELECT tableowner, rowsecurity, (SELECT count(*) FROM $schema.parcels)
    FROM pg_tables WHERE schemaname='$schema' AND tablename='parcels'")" 'custodian|t|3'
client deployer "SET ROLE custodian; CREATE TABLE $schema.later(i int); CREATE TABLE other.later(i int)"
sql "CREATE TABLE $schema.unrelated(i int)"
# Check effective rights, including inherited and PUBLIC grants, before exercising them.
for login in reader writer operator deployer; do
    rights=
    usage=f
    case "$login" in
        reader)
            rights=SELECT
            usage=t
            ;;
        writer)
            rights=SELECT,$write
            usage=t
            ;;
    esac
    expect "$login schema" "$(client "$login" "SELECT has_schema_privilege('$schema','USAGE'),
        has_schema_privilege('$schema','CREATE'), has_schema_privilege('$schema','USAGE WITH GRANT OPTION')")" "$usage|f|f"
    # Table ACLs alone miss grants on individual columns.
    expect "$login extra column rights" "$(sql "SELECT count(*)
        FROM unnest(ARRAY['$schema.parcels','$schema.later','other.later','$schema.unrelated']) AS objects(rel)
        CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','REFERENCES']) AS privileges(p)
        WHERE (has_any_column_privilege('$login',rel,p) AND NOT has_table_privilege('$login',rel,p))
           OR has_any_column_privilege('$login',rel,p || ' WITH GRANT OPTION')")" 0
    for rel in "$schema.parcels" "$schema.later" other.later "$schema.unrelated"; do
        expected=${rights:--}
        case "$rel" in other.later | *.unrelated) expected=- ;; esac
        expect "$login $rel" "$(sql "SELECT coalesce(string_agg(p ||
            CASE WHEN has_table_privilege('$login','$rel',p || ' WITH GRANT OPTION')
                THEN '*' ELSE '' END,',' ORDER BY n),'-')
            FROM unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN'])
                WITH ORDINALITY AS privileges(p,n)
            WHERE has_table_privilege('$login','$rel',p)")" "$expected"
    done
done
for login in reader writer; do
    expect "$login path" "$(client "$login" "CREATE TEMP TABLE parcels (i int);
        SELECT (current_schemas(true))[1:2], 'parcels'::regclass = '$schema.parcels'::regclass")" "{pg_catalog,$schema}|t"
    qty=11
    if [ "$login" = writer ]; then qty=22; fi
    expect "$login rows" "$(client "$login" 'SELECT tenant,qty FROM parcels ORDER BY tenant')" "$login|$qty"
done
deny reader "INSERT INTO parcels VALUES ('reader',44)" 'permission denied'
client writer "INSERT INTO parcels VALUES ('writer',44); INSERT INTO later VALUES (1)"
expect 'writer after insert' "$(client writer 'SELECT tenant,qty FROM parcels ORDER BY qty')" 'writer|22
writer|44'
expect 'reader after insert' "$(client reader 'SELECT tenant,qty FROM parcels')" 'reader|11'
expect 'future read' "$(client reader 'SELECT i FROM later')" 1
deny writer "INSERT INTO parcels VALUES ('reader',55)" 'row-level security'
qty=44
if [ "$schema" = depot ]; then
    deny writer "UPDATE parcels SET tenant='third' WHERE qty=44" 'row-level security'
    client writer "UPDATE parcels SET qty=45 WHERE qty=44 OR tenant IN ('third','reader')"
    qty=45
fi
expect 'durable rows' "$(sql "SELECT tenant,qty FROM $schema.parcels ORDER BY tenant,qty")" "reader|11
third|33
writer|22
writer|$qty"

# Use the extended protocol. SQL literals would remain visible regardless of parameter limits.
token=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
psql -XAtq -U writer -v ON_ERROR_STOP=1 -v token="$token" > "$work/result" << 'SQL'
SELECT length($1::text) /* audit_bind */
\bind :token
\g
SQL
expect 'bound bytes' "$(cat "$work/result")" 32
status=0
psql -XAtq -U writer -v ON_ERROR_STOP=1 -v token="$token" > "$work/failure" 2>&1 << 'SQL' || status=$?
SELECT length($1::text) / 0 /* audit_error */
\bind :token
\g
SQL
[ "$status" = 3 ] && grep -q 'division by zero' "$work/failure" || exit 1
grep -q 'execute .*audit_bind' "$work/log"
grep -q 'STATEMENT: .*audit_error' "$work/log"
if grep -Fq "$token" "$work/log"; then
    echo 'Leaked bound value' >&2
    exit 1
fi
expect 'parameter limits' "$(client writer "SELECT current_setting('log_parameter_max_length'),current_setting('log_parameter_max_length_on_error')")" '0|0'
echo "Verified $release $schema access and log redaction."
