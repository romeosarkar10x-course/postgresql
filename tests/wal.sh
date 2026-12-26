#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-wal.sql << 'SQL'$/,/^SQL$/p" fieldwork/wal.md | sed '1d;$d' > "$scratch/example"
sed 's/isdirty AS/NOT NOT isdirty AS/;s/block_fpi_length AS/coalesce(block_fpi_length,0) AS/' "$scratch/example" > "$scratch/alternative"
sed 's/CREATE VIEW resident/CREATE TABLE resident/' "$scratch/example" > "$scratch/stale"
sed 's/isdirty AS/true AS/' "$scratch/example" > "$scratch/dirty"
sed 's/FROM pg_buffercache/FROM pg_buffercache CROSS JOIN generate_series(1,2)/' "$scratch/example" > "$scratch/duplicate"
sed 's/start_lsn AS/end_lsn AS/' "$scratch/example" > "$scratch/end"
sed 's/block_fpi_length AS/0 AS/' "$scratch/example" > "$scratch/noimage"
sed "s/WHERE relfilenode/WHERE stage='first' AND relfilenode/" "$scratch/example" > "$scratch/first"
run() {
    status=0
    ./fieldwork/run.sh wal "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Fxq 'reload shared_reads|shared_hits 1|0' "$scratch/log"
    grep -Fxq 'repeat shared_reads|shared_hits 0|1' "$scratch/log"
    grep -Eq '^first[|][0-9A-F/]+[|][1-9][0-9]*[|][1-9][0-9]*$' "$scratch/log"
    grep -Eq '^second[|][0-9A-F/]+[|][1-9][0-9]*[|]0$' "$scratch/log"
    grep -Fq 'redo done at' "$scratch/log"
    case "$1" in harbour) total=46 ;; depot) total=147 ;; esac
    grep -Fxq "$total" "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour wal."
    run depot example 0 "Verified $release depot wal."
    run depot alternative 0 "Verified $release depot wal."
    for error in stale dirty duplicate; do
        run harbour "$error" 1 'Expected current stock buffer and dirty flag.'
    done
    for error in end noimage first; do
        run harbour "$error" 1 'Expected each stock update LSN, record length and image length.'
    done
done
