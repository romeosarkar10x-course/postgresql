#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
log=$(mktemp)
trap 'rm -f "$log"' EXIT
for release in 17.12 18.7; do
    status=0
    ./fieldwork/run.sh fdw "$release" > "$log" 2>&1 || status=$?
    cat "$log"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ]
    remaining=$(docker ps -aq --filter "name=^/$name$")
    [ -z "$remaining" ]
    [ "$status" = 0 ]
    grep -Fxq 'Rejected: password authentication failed for user' "$log"
    grep -Fxq 'Rejected: permission denied for table orders' "$log"
    grep -Fxq 'Rejected: Connection refused' "$log"
    [ "$(grep -c 'Remote SQL:' "$log")" = 3 ]
    [ "$(grep -c 'Remote SQL: .* JOIN ' "$log")" = 1 ]
    grep -Fxq 'Identical reports: 999 rows' "$log"
    grep -Fxq 'Local|east snapshots: 0|0 1|0 1|1' "$log"
    grep -Fxq 'Rollback and lost connection: journal=0 east=0 west=0' "$log"
    [ "$(grep -Fxc 'Rejected: 23503' "$log")" = 2 ]
    grep -Exq 'Partial journal[|]east[|]west=0[|](1[|]0|0[|]1)' "$log"
    grep -Fxq 'Repair 1 journal=east=west={41,42}' "$log"
    grep -Fxq 'Repair 2 journal=east=west={41,42}' "$log"
    grep -Fxq "Verified $release fdw." "$log"
done
