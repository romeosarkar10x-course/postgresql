#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export LC_ALL=C
for release in 17.12 18.7; do
    awk -F '\t' '($3=="client" || $3=="server") && $4!="psql" {print $4}' "manual/$release.tsv" | sort > "$scratch/expected"
    [ "$(wc -l < "$scratch/expected")" = 34 ]
    for brief in harbour depot; do
        log=$scratch/log
        ./fieldwork/run.sh utilities "$release" "$brief" > "$log" 2>&1 || {
            cat "$log"
            exit 1
        }
        for outcome in ok rejected; do
            awk -v outcome="$outcome" '$1==outcome {print $2}' "$log" | sort > "$scratch/actual"
            diff -u "$scratch/expected" "$scratch/actual"
        done
        grep -Fx "Verified $release $brief utilities." "$log"
        name=$(sed -n 's/^Fieldwork container //p' "$log")
        [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    done
done
