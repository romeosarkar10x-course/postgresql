#!/bin/sh
set -eu
archives=$(realpath "${1:?archive directory}")
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
run() {
    expected=$1
    shift
    status=0
    ./fieldwork/run.sh source-build "$@" > "$scratch/run" 2>&1 || status=$?
    cat "$scratch/run"
    [ "$status" = "$expected" ]
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/run")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ]
}
for release in 17.12 18.7; do
    echo invalid > "$scratch/postgresql-$release.tar.bz2"
    if sh fieldwork/build-source.sh "$scratch" "$release" 8 "$scratch/rejected" > "$scratch/log" 2>&1; then exit 1; fi
    grep -F "postgresql-$release.tar.bz2: FAILED" "$scratch/log"
    [ ! -e "$scratch/rejected" ]
    for kb in 8 16; do
        stage=$scratch/$release-$kb
        timeout -k 10 1200 sh fieldwork/build-source.sh "$archives" "$release" "$kb" "$stage" > "$scratch/log" 2>&1 || {
            tail -40 "$scratch/log"
            exit 1
        }
        grep -Fx "postgres (PostgreSQL) $release-course" "$scratch/log"
        run 1 "$release" "$((24 - kb))" "$stage"
        grep -F "Expected $release-course with" "$scratch/run"
        run 0 "$release" "$kb" "$stage"
        grep -F "Verified $release-course|$((kb * 1024)) with 2 loads and 24 units after restart" "$scratch/run"
    done
done
run 1 18.7 8 "$scratch/17.12-8"
grep -F 'Unexpected staged version' "$scratch/run"
run 0 18.7 8 "$scratch/18.7-8"
