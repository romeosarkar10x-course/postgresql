#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
log=$(mktemp)
trap 'rm -f "$log"' EXIT
run() {
    status=0
    ./fieldwork/run.sh managed "$1" "$2" > "$log" 2>&1 || status=$?
    cat "$log"
    [ "$status" = "$3" ]
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    grep -Fxq "Managed incident $1 $2" "$log"
    grep -Fq 'ERROR:  42501:' "$log"
    grep -Fxq 'Export complete. Acknowledged sales=2' "$log"
    grep -Fxq 'Idle checkout transactions 1 -> 0' "$log"
    grep -Fxq '2|720' "$log"
    if grep -Fq '3|110' "$log"; then exit 1; fi
    if [ "$2" = reconnect ]; then
        grep -Fxq 'Decision: reconnect' "$log"
        grep -Fxq '1|350' "$log"
        return
    fi
    grep -Fxq 'Rejected stale export: missing sale 2' "$log"
    if [ "$2" = gap ]; then
        grep -Fq 'No replay authorization.' "$log"
        if grep -Fq 'candidate reconciled' "$log"; then exit 1; fi
    else
        grep -Fxq 'Decision: candidate reconciled, hold for routing approval' "$log"
        grep -Fxq '1|350' "$log"
    fi
}
for pin in 17.12 18.7; do
    run "$pin" reconnect 0
    run "$pin" loss 0
    run "$pin" gap 3
done
