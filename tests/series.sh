#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
for release in 17.12 18.7; do
    file=$(awk -v major="${release%%.*}" '$2 ~ ("postgresql-" major "-cron_") {print $2}' fieldwork/series.sha256)
    echo damaged > "$scratch/${file##*/}"
    if SERIES_PACKAGES=$scratch ./fieldwork/run.sh series "$release" > "$log" 2>&1; then exit 1; fi
    grep -Fq FAILED "$log"
    status=0
    ./fieldwork/run.sh series "$release" > "$log" 2>&1 || status=$?
    cat "$log"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ]
    remaining=$(docker ps -aq --filter "name=^/$name$")
    [ -z "$remaining" ]
    [ "$status" = 0 ]
    for worker in cron external; do
        grep -Fxq "$worker|1/10,0/-,1/20,0/-" "$log"
        [ "$(grep -Fxc "$worker|2/17,0/-,1/20,1/0" "$log")" = 2 ]
    done
    grep -Fxq 'External tick 1 missed' "$log"
    grep -Fxq 'External tick 2 missed' "$log"
    grep -Fxq 'Cron history: at least two seconds between successful runs across outage' "$log"
    grep -Fxq 'Overlapping ticks: cron=one running external=busy' "$log"
    grep -Fxq 'After restart: cron serialized successive runs, external retry refreshed' "$log"
    grep -Fxq 'Restored day1: UTF8 and JSONB preserved, alert hits={10,7}, expired writes rejected' "$log"
    grep -Fxq "Verified $release series." "$log"
done
