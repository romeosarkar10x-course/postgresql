#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
[ "$#" = 1 ] || exit 2
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
export PGHOST=/no/such/socket PGUSER=missing PGDATABASE=missing PGOPTIONS=-cno_such_setting=1
for release in 17.12 18.7; do
    archive=postgresql-$release.tar.bz2
    echo bad > "$scratch/$archive"
    if ./fieldwork/run.sh upstream "$release" "$scratch" > "$log" 2>&1; then exit 1; fi
    grep -Fq "$archive: FAILED" "$log"
    [ ! -e "$(awk '/^Private workspace / {print $4}' "$log")" ]
    status=0
    DRILL_TIMEOUT=1 ./fieldwork/run.sh upstream "$release" "$1" > "$log" 2>&1 || status=$?
    [ "$status" = 124 ]
    workspace=$(awk '/^Private workspace / {print $4}' "$log")
    [ -n "$workspace" ] && [ ! -e "$workspace" ] || exit 1
    ./fieldwork/run.sh upstream "$release" "$1" > "$log" 2>&1 || {
        cat "$log"
        exit 1
    }
    cat "$log"
    workspace=$(awk '/^Private workspace / {print $4}' "$log")
    [ -n "$workspace" ] && [ ! -e "$workspace" ] || exit 1
    [ "$(grep -c '^Result: PASS' "$log")" = 2 ]
    grep -Fxq "Verified $release upstream." "$log"
done
