#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
log=$(mktemp)
trap 'rm -f "$log"' EXIT
run() {
    rows=$1
    release=$2
    expected=$3
    shift 3
    status=0
    DRILL_ROWS=$rows ./fieldwork/run.sh rollout "$@" > "$log" 2>&1 || status=$?
    cat "$log"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$expected" ]
    grep -Fxq "Parcel rollout on $release" "$log"
    for code in 55P03 23514 57014 23505; do grep -Fq "ERROR:  $code:" "$log"; done
    grep -Fxq "Interrupted batch rolled back. $((rows - 8)) rows still missing kg." "$log"
    grep -Fxq 'Empty batch with one locked row remaining' "$log"
    grep -Fxq 'Invalid unique index detected. Rebuilding for lookup only.' "$log"
    grep -Fxq 'Rollback started with a v2 update in flight. v1 still reads 40 g.' "$log"
    grep -Fxq 'Drained v2 after it read the committed v1 correction of 888 g.' "$log"
    if [ "$expected" = 1 ]; then
        grep -Fxq 'Contraction blocked. v1 expected 444 g from the drained v2 write.' "$log"
        if grep -Eq 'Retiring v1|ERROR:  42703:|contracted' "$log"; then exit 1; fi
        return
    fi
    for port in 5432 5433; do
        grep -Fxq "v1 and v2 verified $((rows + 2)) parcel weights on port $port." "$log"
    done
    grep -Fq 'ERROR:  42703:' "$log"
    grep -Fxq "Verified $((rows + 3)) parcels on both servers." "$log"
}
run 25 17.12 0
run 25 18.7 0 18.7
for release in 17.12 18.7; do
    run 46 "$release" 0 "$release"
    run 16 "$release" 1 "$release" wrong-unit
done
