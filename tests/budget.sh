#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-budget.sql << 'SQL'$/,/^SQL$/p" fieldwork/budget.md | sed '1d;$d' > "$scratch/example"
sed 's/(work_kb + work_kb\*multiplier)/work_kb*(multiplier+1)/;s/1.25/125.0\/100/g' "$scratch/example" > "$scratch/alternative"
sed 's/CREATE VIEW/CREATE TABLE/' "$scratch/example" > "$scratch/stale"
sed 's/1+workers/workers/' "$scratch/example" > "$scratch/leader"
sed 's/maintenance_kb\*2/maintenance_kb/' "$scratch/example" > "$scratch/maintenance"
sed 's/work_kb\*multiplier/work_kb/' "$scratch/example" > "$scratch/hash"
sed 's/correct AND //' "$scratch/example" > "$scratch/lost"
sed 's/clients <= slots AND //' "$scratch/example" > "$scratch/pool"
sed 's/AND projected_kb <= 65536//' "$scratch/example" > "$scratch/ram"
sed 's/AND ms <= max_ms //' "$scratch/example" > "$scratch/slow"
sed 's/AND temp_bytes <= max_temp//' "$scratch/example" > "$scratch/spill"
sed 's/max(ms)/avg(ms)/' "$scratch/example" > "$scratch/mean"
run() {
    status=0
    ./fieldwork/run.sh budget "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Eq '^edge[|]65536[|]125[.]0+[|]250[.]0+[|]t$' "$scratch/log"
    grep -Eq '^peak[|]overlap[|][1-9][0-9]*[|]2$' "$scratch/log"
    [ "$(grep -c '^vacuum|' "$scratch/log")" = 2 ]
    for phase in churn overlap clean rebuilt; do
        grep -q "^$phase|" "$scratch/log"
    done
    for trial in base1 base2 base3 replay; do
        grep -Eq "^$trial[|][0-9.]+[|]t[|][1-9][0-9]*[|][1-9][0-9]*$" "$scratch/log"
    done
    grep -Eq '^lost[|][0-9.]+[|]f[|]' "$scratch/log"
    grep -Eq '^ram[|][0-9.]+[|]t[|]0[|]0$' "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour budget."
    run depot alternative 0 "Verified $release depot budget."
    for error in stale leader maintenance hash lost pool ram slow spill mean; do
        run harbour "$error" 1 'Expected the repeat limits, memory projection and independent admission checks.'
    done
done
