#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-roles.sql << 'SQL'$/,/^SQL$/p" fieldwork/operations.md | sed '1d;$d' > "$scratch/example"
sed -e 's/harbour/depot/g' -e 's/GRANT INSERT/GRANT INSERT, UPDATE/g' "$scratch/example" > "$scratch/practice"
sed -e 's/current_user/session_user/g' -e 's/ USING (tenant = session_user) WITH CHECK (tenant = session_user)/ USING (tenant = session_user)/' \
    -e 's/ALTER DEFAULT PRIVILEGES/ALTER DEFAULT PRIVILEGES FOR ROLE custodian/' "$scratch/practice" > "$scratch/alternative"
sed 's/INHERIT FALSE/INHERIT TRUE/' "$scratch/practice" > "$scratch/inherit"
sed '/GRANT reader TO writer/s/SET FALSE/SET TRUE/' "$scratch/practice" > "$scratch/switch"
sed '/DEFAULT PRIVILEGES.*SELECT/d' "$scratch/practice" > "$scratch/future"
sed '/DEFAULT PRIVILEGES/s/ IN SCHEMA depot//' "$scratch/practice" > "$scratch/global"
sed 's/, pg_temp//' "$scratch/practice" > "$scratch/shadow"
sed 's/WITH CHECK (tenant = current_user)/WITH CHECK (true)/' "$scratch/practice" > "$scratch/leak"
sed '/log_parameter_max_length_on_error/d' "$scratch/practice" > "$scratch/error"
sed '/log_parameter_max_length =/d' "$scratch/practice" > "$scratch/bind"
sed '/ENABLE ROW/a ALTER TABLE depot.parcels FORCE ROW LEVEL SECURITY;' "$scratch/practice" > "$scratch/force"
sed 's/GRANT SELECT ON depot.parcels TO reader;/GRANT SELECT ON depot.parcels TO reader WITH GRANT OPTION;/' "$scratch/practice" > "$scratch/delegate"
sed 's/USING (tenant = current_user)/USING (true)/' "$scratch/practice" > "$scratch/visible"
sed 's/USAGE ON SCHEMA depot TO reader;/USAGE ON SCHEMA depot TO reader WITH GRANT OPTION;/' "$scratch/practice" > "$scratch/schema"
sed '$a GRANT UPDATE(qty) ON depot.parcels TO reader;' "$scratch/practice" > "$scratch/column"
sed '$a GRANT SELECT(tenant) ON depot.parcels TO operator;' "$scratch/practice" > "$scratch/operator"
run() {
    status=0
    ./fieldwork/run.sh roles "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        grep -Fq 'owner bypass custodian|t|3' "$scratch/log"
        grep -Fq 'writer denied 42501 row-level security' "$scratch/log"
        grep -Fq "Verified $release $1 access and log redaction." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'writer|44'
    run depot inherit 1 'deployer|custodian|t|t|f'
    run depot switch 1 'writer|reader|t|t|f'
    run depot future 1 'Expected SELECT'
    run depot global 1 'reader other.later SELECT'
    run depot delegate 1 'reader extra column rights 1'
    run depot schema 1 'reader schema t|f|t'
    run depot column 1 'reader extra column rights 1'
    run depot operator 1 'operator extra column rights 1'
    run depot visible 1 'Expected reader|11'
    run depot shadow 1 'Expected {pg_catalog,depot}|t'
    run depot leak 1 'Expected 42501 for writer: INSERT'
    run depot force 1 'owner bypass custodian|t|0'
    run depot error 1 'Leaked bound value'
    run depot bind 1 'Leaked bound value'
    run depot alternative 0 'writer|45'
    run depot practice 0 'writer|45'
done
