#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-partitions.sql << 'SQL'$/,/^SQL$/p" fieldwork/partitions.md | sed '1d;$d' > "$scratch/example"
sed -e 's/20/40/g;s/30/55/g;s/1,3/2,4,7/;s/MODULUS 2/MODULUS 3/' "$scratch/example" > "$scratch/practice"
echo 'CREATE TABLE bin_2 PARTITION OF bins FOR VALUES WITH (MODULUS 3, REMAINDER 2);' >> "$scratch/practice"
sed -e 's/2,4,7/7,2,4/' -e 's/integer/int4/g' -e '/^WITH moved/,/^INSERT INTO incoming/c\
INSERT INTO incoming SELECT id FROM overflow WHERE id BETWEEN 40 AND 54;\
DELETE FROM overflow WHERE id BETWEEN 40 AND 54;' "$scratch/practice" > "$scratch/alternative"
sed '/^WITH moved/,/^INSERT INTO incoming/d' "$scratch/practice" > "$scratch/conflict"
sed '/^WITH moved/,/^INSERT INTO incoming/c DELETE FROM overflow WHERE id BETWEEN 40 AND 54;' "$scratch/practice" > "$scratch/lost"
sed '/DETACH/d' "$scratch/practice" > "$scratch/attached"
sed '/DETACH/a ALTER TABLE retired RENAME TO old; CREATE TABLE retired AS TABLE old;' "$scratch/practice" > "$scratch/copy"
sed 's/TO (55)/TO (56)/' "$scratch/practice" > "$scratch/bound"
sed 's/2,4,7/2,4,7,101/' "$scratch/practice" > "$scratch/extra"
sed 's/lanes DEFAULT/lanes FOR VALUES IN (0,1,NULL)/' "$scratch/practice" > "$scratch/default"
sed '/bin_2/d' "$scratch/practice" > "$scratch/gap"
sed 's/bin_0/temp_bin/;s/bin_1/bin_0/;s/temp_bin/bin_1/' "$scratch/practice" > "$scratch/swapped"
run() {
    status=0
    ./fieldwork/run.sh partitions "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        grep -Fxq 'detached archive f|{1,9}' "$scratch/log"
        grep -Fxq 'range routes 1|overflow' "$scratch/log"
        grep -Fxq 'null|overflow' "$scratch/log"
        grep -Fxq "list routes express|{$5}" "$scratch/log"
        grep -Fxq "hash rows, buckets and correct routes 101|$6|t" "$scratch/log"
        grep -Fxq 'pruning off active_loads:0,incoming:1,overflow:0' "$scratch/log"
        grep -Fxq 'pruning on incoming:1' "$scratch/log"
        grep -Fxq "Verified $release $1 partitions." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'incoming|{21,22,28}' 1,3 2
    run depot example 3 'violated by some row'
    run depot conflict 3 'updated partition constraint for default partition'
    run depot lost 1 'incoming|{42}'
    run depot attached 1 'detached archive t|{1,9}'
    run depot copy 1 'Expected '
    run depot bound 1 '55|incoming'
    run depot extra 1 'list bound {2,4,7,101}'
    run depot default 1 'lanes|l|id|integer|-|2'
    run depot gap 1 'bins|h|id|integer|-|2'
    run depot swapped 1 '101|3|f'
    run depot alternative 0 'incoming|{41,42,53}' 2,4,7 3
    run depot practice 0 'incoming|{41,42,53}' 2,4,7 3
done
