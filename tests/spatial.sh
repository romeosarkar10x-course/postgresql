#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
run() {
    status=0
    ./fieldwork/run.sh spatial "$release" "$1" "$2" > "$log" 2>&1 || status=$?
    cat "$log"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$3" ]
    [ "$status" != 124 ] || return 0
    grep -Fq '4326 degrees=0.01 geography_m=558.00 3857_m=1113.19 mixed=rejected index=dock_radius ids={1}' "$log"
    grep -Eq '^exact\|20\|10\|[0-9]+\.[0-9]+$' "$log"
    grep -Eq "^ef=$1 recall=[01]\.[0-9]+ p95_ms=[0-9]+\.[0-9]+ index_bytes=[1-9][0-9]*$" "$log"
    grep -Fxq "recall_ok=$4 latency_ok=$5 storage_ok=$6" "$log"
    if [ "$status" = 0 ]; then
        grep -Fxq "Verified $release ef=$1 budget=$2." "$log"
    fi
}
for release in 17.12 18.7; do
    file=$(awk 'NR==1 {print $2}' fieldwork/spatial.sha256)
    echo damaged > "$scratch/${file##*/}"
    if SPATIAL_PACKAGES=$scratch ./fieldwork/run.sh spatial "$release" 120 standard > "$log" 2>&1; then exit 1; fi
    grep -Fq FAILED "$log"
    DRILL_TIMEOUT=1 run 120 standard 124
    run 120 standard 0 t t t
    run 80 standard 0 t t t
    run 2 standard 1 f t t
    grep -Fq 'hnsw|20|2|' "$log"
    run 120 rush 1 t f t
    run 120 compact 1 t t f
done
