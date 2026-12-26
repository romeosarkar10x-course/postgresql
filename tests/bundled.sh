#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export LC_ALL=C
for release in 17.12 18.7; do
    # SPI is a heading for four separately installed triggers.
    awk -F '\t' '($2=="contrib" && $1!="contrib-spi") || $2=="contrib-spi" {
        split($4, words, " "); print words[2]
    }
    $2 ~ /^contrib-prog-(client|server)$/ && $3=="program" {print $4}' "manual/$release.tsv" | sort > "$scratch/expected"
    log=$scratch/log
    ./fieldwork/run.sh bundled "$release" > "$log" 2>&1 || {
        cat "$log"
        exit 1
    }
    awk '$1=="verified" {print $2}' "$log" | sort > "$scratch/actual"
    diff -u "$scratch/expected" "$scratch/actual"
    grep -Fx "Verified $release bundled." "$log"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
done
