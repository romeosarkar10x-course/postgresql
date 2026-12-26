#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-storage.sql << 'SQL'$/,/^SQL$/p" fieldwork/storage.md | sed '1d;$d' > "$scratch/example"
sed 's/pg_stat_file(path)/pg_stat_file(path,true)/' "$scratch/example" > "$scratch/alternative"
sed "s/(pg_stat_file(path)).size/pg_relation_size('spool')/" "$scratch/example" > "$scratch/whole"
sed "s/('init',0,'_init')/('main',0,'')/" "$scratch/example" > "$scratch/duplicate"
sed 's/pg_column_size(v)/octet_length(v)/' "$scratch/example" > "$scratch/logical"
sed 's/CREATE VIEW sizes/CREATE MATERIALIZED VIEW sizes/' "$scratch/example" > "$scratch/stale"
run() {
    status=0
    ./fieldwork/run.sh storage "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Eq "^main[|]1[|]pg_tblspc/.+[.]1[|]$5$" "$scratch/log"
    grep -Eq '^init[|]0[|].+_init[|]0$' "$scratch/log"
    grep -Eq '^memo[|][0-9]+[|][0-9]+[|]pglz$' "$scratch/log"
    grep -Fxq 'vacuumed heap|toast_heap|total|live_chunks|dead_chunks|free_bytes' "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour storage." 8192
    run depot example 0 "Verified $release depot storage." 57344
    run depot alternative 0 "Verified $release depot storage." 57344
    for error in whole duplicate; do
        run harbour "$error" 1 'Expected all physical files with individual lengths.'
    done
    for error in logical stale; do
        run harbour "$error" 1 'Expected current stored and logical sizes and compression.'
    done
done
