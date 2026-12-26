#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-heap.sql << 'SQL'$/,/^SQL$/p" fieldwork/heap.md | sed '1d;$d' > "$scratch/example"
sed "s/pg_visibility_map('parcels',0)/pg_visibility('parcels',0)/" "$scratch/example" > "$scratch/alternative"
sed "s/t_ctid AS link/('(0,'||lp||')')::tid AS link/" "$scratch/example" > "$scratch/self"
sed 's/,0));$/,0)) WHERE lp_flags=1;/' "$scratch/example" > "$scratch/normal"
sed 's/CREATE VIEW slots/CREATE MATERIALIZED VIEW slots/' "$scratch/example" > "$scratch/stale"
sed 's/all_frozen AS frozen/false AS frozen/' "$scratch/example" > "$scratch/unfrozen"
sed 's/all_frozen AS frozen/nullif(all_frozen,true) AS frozen/' "$scratch/example" > "$scratch/null"

sed 's/all_visible AS visible/true AS visible/' "$scratch/example" > "$scratch/visible"
run() {
    status=0
    ./fieldwork/run.sh heap "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Fxq "1|2|$5|0|||||" "$scratch/log"
    grep -Fq 'HEAP_XMIN_FROZEN' "$scratch/log"
    grep -Eq '^retained visible=false frozen=false .*Index Only Scan.+[|][1-9][0-9]*$' "$scratch/log"
    grep -Eq '^pruned visible=true frozen=false .*Index Only Scan.+[|]0$' "$scratch/log"
    grep -Eq '^frozen visible=true frozen=true .*Index Only Scan.+[|]0$' "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour heap." 4
    run depot example 0 "Verified $release depot heap." 9
    run depot alternative 0 "Verified $release depot heap." 9
    for error in self normal stale; do
        run harbour "$error" 1 'Expected every line pointer and its current raw header.'
    done
    for error in visible unfrozen null; do
        run harbour "$error" 1 'Expected current all-visible and all-frozen bits.'
    done
done
