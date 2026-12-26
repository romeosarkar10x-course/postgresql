#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-pooling.sql << 'SQL'$/,/^SQL$/p" fieldwork/pooling.md | sed '1d;$d' > "$scratch/example"
sed 's/t.owner = wanted/wanted IN (t.owner)/' "$scratch/example" > "$scratch/alternative"
sed "s/t.owner = wanted/t.owner = current_setting('desk.tenant')/" "$scratch/example" > "$scratch/stale"
sed 's/t.owner = wanted/t.owner IS NOT DISTINCT FROM wanted/' "$scratch/example" > "$scratch/unowned"
sed 's/t.owner = wanted/true/' "$scratch/example" > "$scratch/all"
# An unverified executable must never reach Docker.
read -r hash first < fieldwork/pooling.sha256
echo corrupt > "$scratch/$first"
if POOL_PACKAGES="$scratch" ./fieldwork/run.sh pooling 17.12 harbour "$scratch/example" > "$scratch/log" 2>&1; then exit 1; fi
grep -Fq "$first: FAILED" "$scratch/log"
if grep -q '^Fieldwork container' "$scratch/log"; then exit 1; fi
run() {
    status=0
    ./fieldwork/run.sh pooling "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Fxq 'PgBouncer 1.24.1' "$scratch/log"
    for mode in direct session transaction statement; do
        case "$mode" in
            direct | session) state=clean ;;
            *) state=inherited ;;
        esac
        grep -Eq "^$mode [0-9]+ -> [0-9]+, $state, named 42/43$" "$scratch/log"
        grep -Fxq "$mode isolated after reuse" "$scratch/log"
        if [ "$mode" != statement ]; then
            grep -Fxq "$mode local state cleared on commit and rollback" "$scratch/log"
        fi
    done
    grep -Fxq 'statement BEGIN rejected' "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour pooling."
    run depot alternative 0 "Verified $release depot pooling."
    for error in stale unowned all; do
        run depot "$error" 1 "Expected only the requested tenant's tickets after reuse."
    done
done
