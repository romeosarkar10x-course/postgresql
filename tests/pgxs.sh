#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
sh fieldwork/build-pgxs.sh "$@"
log=$(mktemp)
trap 'rm -f "$log"' EXIT
for release in 17.12 18.7; do
    status=0
    ./fieldwork/run.sh pgxs "$release" > "$log" 2>&1 || status=$?
    cat "$log"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ]
    remaining=$(docker ps -aq --filter "name=^/$name$")
    [ -z "$remaining" ]
    [ "$status" = 0 ]
    grep -Fxq "Verified $release parcels." "$log"
    grep -Fxq 'upgraded|1.1|9|3|2' "$log"
    grep -Fxq 'removed|t|9' "$log"
done
