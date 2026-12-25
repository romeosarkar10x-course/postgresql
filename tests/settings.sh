#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
# Exercise the actual published example.
sed -n "/^cat > harbour-settings.sql << 'SQL'$/,/^SQL$/p" fieldwork/operations.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/practice" << 'SQL'
\if :apply
ALTER SYSTEM SET work_mem = '6MB';
ALTER SYSTEM SET max_connections = 120;
ALTER DATABASE depot SET work_mem = '9MB';
ALTER ROLE clerk SET work_mem = '15MB';
ALTER ROLE clerk IN DATABASE depot SET work_mem = '18MB';
\elif :session
SET work_mem = '20MB';
\else
ALTER ROLE clerk IN DATABASE depot RESET work_mem;
ALTER ROLE clerk RESET work_mem;
ALTER DATABASE depot RESET work_mem;
ALTER SYSTEM RESET work_mem;
ALTER SYSTEM RESET max_connections;
\endif
SQL
sed -e "s/SET work_mem = '20MB';/SELECT set_config('work_mem','20480kB',false);/" \
    -e 's/ALTER ROLE/ALTER USER/g' "$scratch/practice" > "$scratch/alternative"
sed '/ALTER SYSTEM SET max_connections/d' "$scratch/practice" > "$scratch/no-restart"
sed '/IN DATABASE/d' "$scratch/practice" > "$scratch/scope"
sed '/ALTER SYSTEM RESET max_connections/d' "$scratch/practice" > "$scratch/dirty"
sed "s/SET work_mem = '20MB';/SET LOCAL work_mem = '20MB';/" "$scratch/practice" > "$scratch/local"
run() {
    status=0
    ./fieldwork/run.sh settings "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    cat "$scratch/log"
    [ "$status" = "$3" ]
    grep -Fq "$4" "$scratch/log"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" = 0 ]; then
        grep -Fq 'dispatch.conf line 1|work_mem|bad_unit|' "$scratch/log"
        grep -Fq 'reload 100|postmaster|t' "$scratch/log"
        grep -Fq '7168|command line|-' "$scratch/log"
        grep -Fq "Verified $release $1 settings and restored baseline." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'restart 110|postmaster|f'
    run depot no-restart 1 'restart request 0'
    run depot scope 1 'Expected 18432|database user|-'
    run depot local 1 'Expected 20480|session|-'
    run depot dirty 1 'overrides 1'
    run depot alternative 0 'session 20480|session|-'
    run depot practice 0 'restart 120|postmaster|f'
done
