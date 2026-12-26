#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
sed -n "/^cat > decision.sql << 'SQL'$/,/^SQL$/p" fieldwork/fence.md | sed '1d;$d' > "$scratch/example"
sed 's/fenced IS TRUE AND reachable IS FALSE/coalesce(fenced AND NOT reachable, false)/' "$scratch/example" > "$scratch/alternative"
sed 's/fenced IS TRUE AND //' "$scratch/example" > "$scratch/unreachable"
sed 's/IS FALSE/IS NOT TRUE/' "$scratch/example" > "$scratch/unknown"
sed 's/IS FALSE/IS TRUE/' "$scratch/example" > "$scratch/live"
check() {
    echo "$release $site $1 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$2" ] || {
        cat "$log"
        exit 1
    }
}
run() {
    status=0
    ./fieldwork/run.sh fence "$release" "$site" "$scratch/$1" > "$log" 2>&1 || status=$?
    check "$1" "$2"
    if [ "$status" = 1 ]; then
        grep -Fxq 'Unsafe or unavailable promotion decision.' "$log"
        return
    fi
    grep -Fq 'Connection refused' "$log"
    grep -Eq '^partition old_tli=1 old_flush=[0-9A-F]+/[0-9A-F]+ replay=[0-9A-F]+/[0-9A-F]+ promote=false$' "$log"
    fork=$(sed -n 's/^partition .* replay=\([^ ]*\) .*/\1/p' "$log")
    grep -Fxq "new_tli=2 parent=1 fork=$fork" "$log"
    awk '/^ack=2 cents=275 port=5432$/ {sale=NR}
         /^fenced=stopped old_endpoint=no-response promote=true$/ {stop=NR}
         /^server promoted$/ {promotion=NR}
         /^ack=3 cents=390 port=5433$/ {nextsale=NR}
         /25006:/ {probe=NR}
         /^ack=4 cents=425 port=5433$/ {last=NR}
         END {exit !(sale && sale<stop && stop<promotion && promotion<nextsale && nextsale<probe && probe<last)}' "$log"
    grep -Eq '^manual elapsed_ms=[1-9][0-9]*$' "$log"
    grep -Fxq 'missing=2,275' "$log"
    case "$site" in
        harbour)
            grep -Fq "servers diverged at WAL location $fork on timeline 1" "$log"
            grep -Fq 'rewinding from last common checkpoint' "$log"
            grep -Fxq 'checksums=off hints=on rejoin=rewind' "$log"
            ;;
        depot)
            grep -Fq 'target server needs to use either data checksums or "wal_log_hints = on"' "$log"
            grep -Fxq 'checksums=off hints=off rejoin=reseed' "$log"
            ;;
    esac
    grep -Fxq "Verified $release $site writer=5433 replica=5432 retries=1,0 ledger=1,2,3,4." "$log"
}
for release in 17.12 18.7; do
    site=harbour
    for bad in unreachable unknown live; do run "$bad" 1; done
    status=0
    DRILL_TIMEOUT=1 ./fieldwork/run.sh fence "$release" "$site" "$scratch/example" > "$log" 2>&1 || status=$?
    check timeout 124
    ./fieldwork/run.sh fence "$release" "$site" "$scratch/example" > "$log" 2>&1 &
    runner=$!
    for attempt in $(seq 1 100); do
        if grep -q '^ack=1 ' "$log"; then break; fi
        sleep .1
    done
    kill -TERM "$runner"
    status=0
    wait "$runner" || status=$?
    check interrupt 143
    grep -q '^ack=1 ' "$log"
    run example 0
    run example 0
    site=depot
    run alternative 0
done
