#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-json.sql << 'SQL'$/,/^SQL$/p" fieldwork/json.md | sed '1d;$d' > "$scratch/example"
sed "s/NOT (doc ? 'note')/doc->'note' IS NULL/" "$scratch/example" > "$scratch/alternative"
sed "s/NOT (doc ? 'note')/doc->>'note' IS NULL/" "$scratch/example" > "$scratch/null"
sed "s/) IS TRUE/)/" "$scratch/example" > "$scratch/missing"
sed "s/='array'/IS NOT NULL/" "$scratch/example" > "$scratch/type"
sed 's/($2-1)/($2)/' "$scratch/example" > "$scratch/position"
sed 's/to_jsonb($3)/to_jsonb($3::text)/' "$scratch/example" > "$scratch/string"
sed 's/CREATE VIEW/CREATE MATERIALIZED VIEW/' "$scratch/example" > "$scratch/stale"
sed 's/SELECT id,pos/SELECT id,1 AS pos/' "$scratch/example" > "$scratch/ordinal"
cp "$scratch/example" "$scratch/changed"
echo "UPDATE shipments SET raw='{}' WHERE id=5;" >> "$scratch/changed"
sed '/CREATE VIEW/,/AS line;/d' "$scratch/example" > "$scratch/copy"
cat >> "$scratch/copy" << 'SQL'
CREATE VIEW unpacked AS
SELECT id,pos,sku,units,CASE WHEN NOT has_note THEN 'absent' WHEN note IS NULL THEN 'null'
                            ELSE 'value' END AS state,note
FROM headers JOIN items USING(id);
SQL
run() {
    status=0
    ./fieldwork/run.sh json "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    if [ -z "$name" ] || [ -n "$(docker ps -aq --filter "name=^/$name$")" ] || [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        grep -Fq 'Rejected {} with 23514' "$scratch/log"
        grep -Eq '\{ "sku":"old", "sku":"new" \} +\| \{"sku": "new"\} +\| f$' "$scratch/log"
        for phase in before after; do
            if [ "$phase" = before ]; then ids='{1,3}'; else ids='{2,3}'; fi
            grep -Fq "$phase relational IDs $ids" "$scratch/log"
            for op in jsonb_ops jsonb_path_ops; do
                for operator in '@>' '@?'; do
                    grep -E "$phase $op bytes [1-9][0-9]* " "$scratch/log" | grep -F "hits $ids" | grep -Fq "condition (doc $operator"
                done
            done
            grep -Fq "$phase jsonb_ops existence Bitmap Heap Scan rows 3" "$scratch/log"
            grep -Fq "$phase jsonb_path_ops existence Seq Scan rows 3" "$scratch/log"
        done
        grep -Fxq "Verified $release $1 JSON." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 Verified
    run depot example 0 Verified
    run depot alternative 0 Verified
    run harbour null 3 'Check before line positions'
    run depot missing 3 'Accepted invalid items in {}'
    run harbour type 3 'Accepted invalid items in {"items": null}'
    run depot position 3 'Unexpected document change after'
    run harbour string 3 'Unexpected document change after'
    run depot stale 3 'Check after line positions'
    run harbour copy 3 'Read the new line from doc'
    run depot changed 3 'Keep the original receipts intact'
    run harbour ordinal 3 'Check before line positions'
done
