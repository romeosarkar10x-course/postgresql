#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-btree.sql << 'SQL'$/,/^SQL$/p" fieldwork/btree.md | sed '1d;$d' > "$scratch/example"
sed "s@8192@current_setting('block_size')::int@;s/tids IS NOT NULL/cardinality(tids)>1/" "$scratch/example" > "$scratch/alternative"
sed 's/btpo_next AS nxt/blkno+1 AS nxt/' "$scratch/example" > "$scratch/adjacent"
sed 's/CREATE VIEW links/CREATE TABLE links/' "$scratch/example" > "$scratch/stale"
sed "s/WHERE type='l'/WHERE type='l' AND btpo_prev>0/" "$scratch/example" > "$scratch/edge"
sed 's/itemoffset,tids FROM/itemoffset,tids[1:1] AS tids FROM/' "$scratch/example" > "$scratch/short"
sed 's/WHERE tids IS NOT NULL/WHERE true/' "$scratch/example" > "$scratch/singles"
sed 's/CREATE VIEW postings/CREATE TABLE postings/' "$scratch/example" > "$scratch/fixed"
run() {
    status=0
    ./fieldwork/run.sh btree "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    for stage in built churned; do
        grep -Fxq "$stage verified rows, heap TIDs, links, roots and amcheck" "$scratch/log"
        grep -Eq "^$stage[|]packed[|]2[|][0-9]+[|][0-9]+[|][1-9][0-9]*[|][1-9][0-9]*$" "$scratch/log"
        grep -Eq "^$stage[|]plain[|]2[|][0-9]+[|][0-9]+[|]0[|]0$" "$scratch/log"
    done
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour btree."
    run depot example 0 "Verified $release depot btree."
    run depot alternative 0 "Verified $release depot btree."
    for error in adjacent stale edge; do
        run harbour "$error" 1 'Expected every current leaf, both sibling links and free bytes.'
    done
    for error in short singles fixed; do
        run harbour "$error" 1 'Expected each posting list with its complete ordered TID array.'
    done
done
