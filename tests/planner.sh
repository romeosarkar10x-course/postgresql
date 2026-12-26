#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-planner.sql << 'SQL'$/,/^SQL$/p" fieldwork/planner.md | sed '1d;$d' > "$scratch/example"
sed "s/node->>'Node Type'/jsonb_extract_path_text(node,'Node Type')/;s/::int AS estimate/::numeric AS estimate/" "$scratch/example" > "$scratch/alternative"
sed 's/CREATE VIEW/CREATE TABLE/' "$scratch/example" > "$scratch/stale"
sed "s/Plan Rows/Actual Rows/;s/::int AS estimate/::numeric AS estimate/" "$scratch/example" > "$scratch/estimate"
sed "s/'Disk'/'Memory'/" "$scratch/example" > "$scratch/sort"
sed "s/Hash Batches/Original Hash Batches Missing/" "$scratch/example" > "$scratch/hash"
sed "s/Workers Launched/Workers Planned/" "$scratch/example" > "$scratch/shortfall"
sed 's/FROM nodes/FROM nodes CROSS JOIN generate_series(1,2)/' "$scratch/example" > "$scratch/duplicate"
run() {
    status=0
    ./fieldwork/run.sh planner "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    [ "$(grep -c '^result=' "$scratch/log")" = 30 ]
    for trial in skew target joint prepared sort hash pruning jit geqo parallel; do
        for phase in before changed restored; do
            grep -q "^$trial $phase " "$scratch/log"
        done
    done
    grep -Eq '^Gather.*[|]2[|]0$' "$scratch/log"
    grep -Eq '^Gather.*[|]2[|]2$' "$scratch/log"
    grep -Eq '^Sort[|].*[|]t[|][|]$' "$scratch/log"
    grep -Eq '^Hash[|].*[|]t[|][|]$' "$scratch/log"
    grep -Fq '"Functions":' "$scratch/log"
    grep -Fq '(route = $1)' "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour planner."
    run depot alternative 0 "Verified $release depot planner."
    for error in stale duplicate estimate sort hash shortfall; do
        run harbour "$error" 1 'Expected each measured node, rows, spills and workers.'
    done
done
