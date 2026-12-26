#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
sed -n "/^cat > retry.sql << 'SQL'$/,/^SQL$/p" fieldwork/patroni.md | sed '1d;$d' > "$scratch/example"
sed 's/SELECT EXISTS(SELECT FROM added)/SELECT count(*)=1 FROM added/' "$scratch/example" > "$scratch/alternative"
sed 's/SELECT EXISTS(SELECT FROM added)/SELECT true/' "$scratch/example" > "$scratch/unsafe"
check() {
    echo "$release $event $1 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$2" ] || {
        cat "$log"
        exit 1
    }
}
run() {
    status=0
    ./fieldwork/run.sh patroni "$release" "$event" "$scratch/$1" > "$log" 2>&1 || status=$?
    check "$1" "$2"
    [ "$status" = 0 ] || return 0
    cat "$log"
    grep -Fxq "ready release=$release fault=$event voters=3 writer=east replicated=1" "$log"
    retries='[1-9][0-9]*'
    case "$event" in
        leader)
            grep -Fxq 'fenced=east probe=offline route=none' "$log"
            writer=west
            ;;
        minority)
            grep -Fxq 'voters=2 lease=renewed route=east' "$log"
            retries=0
            writer=east
            ;;
        quorum)
            grep -Eq '^voters=1 route=none east=(offline|25006) west=(offline|25006)$' "$log"
            grep -Fxq 'restoring voters' "$log"
            writer=$(sed -n 's/^ack=2 writer=\([^ ]*\) .*/\1/p' "$log")
            ;;
    esac
    grep -Eq "^ack=2 writer=$writer elapsed_ms=[1-9][0-9]* retries=$retries$" "$log"
    case "$writer" in
        east) follower=west ;;
        west) follower=east ;;
        *) exit 1 ;;
    esac
    grep -Fxq "Verified $release $event voters=3 writer=$writer follower=$follower probe=25006 ledger=150,275,390." "$log"
}
for release in 17.12 18.7; do
    event=leader
    file=$(awk 'NR==1 {print $2}' fieldwork/patroni.sha256)
    echo broken > "$scratch/${file##*/}"
    if PATRONI_PACKAGES=$scratch ./fieldwork/run.sh patroni "$release" "$event" "$scratch/example" > "$log" 2>&1; then
        exit 1
    fi
    grep -Fq 'FAILED' "$log"
    DRILL_TIMEOUT=1 run example 124
    ./fieldwork/run.sh patroni "$release" "$event" "$scratch/example" > "$log" 2>&1 &
    runner=$!
    for attempt in $(seq 1 350); do
        if grep -q '^ready ' "$log"; then break; fi
        sleep .1
    done
    kill -TERM "$runner"
    status=0
    wait "$runner" || status=$?
    check interrupt 143
    grep -q '^ready ' "$log"
    run unsafe 1
    grep -Fq 'Unsafe retry' "$log"
    run example 0
    event=minority
    run alternative 0
    event=quorum
    run example 0
done
