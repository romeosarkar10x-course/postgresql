#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-tables.sql << 'SQL'$/,/^SQL$/p" fieldwork/tables.md | sed '1d;$d' > "$scratch/example"
sed -e 's/PRESERVE/DELETE/' -e 's/(11)/(42)/' -e 's/boats/trains/' "$scratch/example" > "$scratch/practice"
sed -e 's/TEMP TABLE/TEMPORARY TABLE/' -e 's/integer/int4/g' \
    -e 's/CREATE TABLE returns () INHERITS (notes);/CREATE TABLE returns (LIKE notes); ALTER TABLE returns INHERIT notes;/' \
    -e 's/LIST/RANGE/' -e 's/IN (42)/FROM (42) TO (43)/' \
    -e "s/schema_name 'public', //" "$scratch/practice" > "$scratch/alternative"
sed 's/DELETE ROWS/DROP/' "$scratch/practice" > "$scratch/drop"
sed 's/TEMP TABLE scratch (id integer) ON COMMIT DELETE ROWS/TABLE scratch (id integer)/' "$scratch/practice" > "$scratch/shared"
sed 's/scratch (id integer)/scratch (id bigint)/' "$scratch/practice" > "$scratch/wide"
sed 's/UNLOGGED TABLE cache/TABLE cache/' "$scratch/practice" > "$scratch/logged"
sed 's/TABLE receipts/UNLOGGED TABLE receipts/' "$scratch/practice" > "$scratch/volatile"
sed 's/() INHERITS (notes)/(LIKE notes)/' "$scratch/practice" > "$scratch/copy"
sed 's/IN (42)/IN (41)/' "$scratch/practice" > "$scratch/bound"
sed 's/trains/boats/' "$scratch/practice" > "$scratch/source"
sed "s/table_name 'trains'/table_name 'trains', updatable 'false'/" "$scratch/practice" > "$scratch/readonly"
sed '/^CREATE FOREIGN/,$d' "$scratch/practice" > "$scratch/local"
echo 'CREATE TABLE manifest AS SELECT 42 AS id;' >> "$scratch/local"
run() {
    status=0
    ./fieldwork/run.sh tables "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        grep -Fxq "sessions before commit|$5" "$scratch/log"
        grep -Fxq "observer|t|1|$5|$5" "$scratch/log"
        grep -Fxq 'after disconnect 0' "$scratch/log"
        grep -Fxq "ONLY notes $5" "$scratch/log"
        grep -Fxq "routed scan local_route|$5" "$scratch/log"
        grep -Fxq 'ONLY routes 0' "$scratch/log"
        grep -Fxq "source changed $(($5 + 2))" "$scratch/log"
        grep -Fxq "foreign write $(($5 + 2))" "$scratch/log"
        rows="{$5,$(($5 + 1))}|$5|{$(($5 + 2)),$(($5 + 3))}"
        grep -Fxq "fast restart $5|$5|$rows" "$scratch/log"
        grep -Fxq "immediate restart $5|empty|$rows" "$scratch/log"
        grep -Fxq "Verified $release $1 table kinds." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'owner|r|t|11' 11
    run depot example 1 'Expected before commit|42'
    run depot drop 1 'relation "scratch" does not exist'
    run depot shared 1 'observer|f|0|42|42'
    run depot wide 1 'Expected before commit|42'
    run depot logged 1 'cache|r|p|f'
    run depot volatile 1 'receipts|r|u|f'
    run depot copy 1 'Expected local_route|routes'
    run depot bound 1 'no partition of relation "routes" found'
    run depot source 1 'foreign read 11'
    run depot readonly 1 'does not allow inserts'
    run depot local 1 'manifest|r|p|f'
    run depot alternative 0 'owner|r|t|empty' 42
    run depot practice 0 'owner|r|t|empty' 42
done
