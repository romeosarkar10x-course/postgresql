#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-processes.sql << 'SQL'$/,/^SQL$/p" fieldwork/executor.md | sed '1d;$d' > "$scratch/example"
sed 's/coalesce(leader_pid,pid)/CASE WHEN leader_pid IS NULL THEN pid ELSE leader_pid END/' "$scratch/example" > "$scratch/alternative"
sed 's/coalesce(leader_pid,pid)/pid/' "$scratch/example" > "$scratch/self"
sed "s/'walwriter',//" "$scratch/example" > "$scratch/omit"
sed "s/wait_event AS event/NULL::text AS event/" "$scratch/example" > "$scratch/blind"
sed "s/,'autovacuum worker'//" "$scratch/example" > "$scratch/launcher"
run() {
    status=0
    ./fieldwork/run.sh processes "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    leader=$(awk '/^leader / {print $2}' "$scratch/log")
    [ "$(grep -Ec "^[0-9]+[|]$leader[|]parallel worker[|]active[|]Lock[|]advisory$" "$scratch/log")" = "$5" ]
    [ "$(grep -Fc "postgres: parallel worker for PID $leader" "$scratch/log")" = "$5" ]
    for role in checkpointer walwriter 'background writer' 'autovacuum launcher' 'autovacuum worker'; do
        grep -Fq "postgres: $role" "$scratch/log"
    done
    grep -Fxq "Verified $release $1 processes." "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 'sum 112507500' 2
    run depot example 0 'sum 312512500' 3
    run depot alternative 0 'sum 312512500' 3
    for error in self omit blind launcher; do
        run harbour "$error" 1 'Expected the live roster including owners and waits.'
    done
done
