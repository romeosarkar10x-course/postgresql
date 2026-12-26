#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-schema.sql << 'SQL'$/,/^SQL$/p" fieldwork/schema.md | sed '1d;$d' > "$scratch/example"
sed "s/ORDER BY k.contype='f'/ORDER BY CASE WHEN k.contype='f' THEN 1 ELSE 0 END/" "$scratch/example" > "$scratch/alternative"
sed "s/LEFT JOIN information_schema/JOIN information_schema/" "$scratch/example" > "$scratch/partial"
sed "s/REFERENCES rebuilt/REFERENCES manifest/" "$scratch/example" > "$scratch/link"
sed 's/LEFT JOIN pg_attrdef d ON/LEFT JOIN pg_attrdef d ON false AND/' "$scratch/example" > "$scratch/default"
sed "s/WHERE table_schema='manifest'/WHERE table_schema='manifest' AND column_name='id'/" "$scratch/example" > "$scratch/visible"
run() {
    status=0
    ./fieldwork/run.sh schema "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    if [ -z "$name" ] || [ -n "$(docker ps -aq --filter "name=^/$name$")" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        grep -Fxq 'curator tables dock,load' "$scratch/log"
        grep -Fxq 'clerk tables load' "$scratch/log"
        grep -Fxq 'clerk columns load.id:1' "$scratch/log"
        grep -Fxq 'expanded report id,units' "$scratch/log"
        grep -Fxq 'clerk keys none' "$scratch/log"
        grep -Fxq 'rejected hidden 42501' "$scratch/log"
        grep -Fxq 'load|column|3|units|numeric(6,2)|f|1.25' "$scratch/log"
        for role in curator clerk; do
            grep -Fxq "Verified $role reconstruction." "$scratch/log"
            grep -Fxq "$role default 1.25" "$scratch/log"
        done
        for rejection in 'foreign-key 23503' 'check 23514' 'unique 23505'; do
            [ "$(grep -Fxc "rejected $rejection" "$scratch/log")" = 2 ]
        done
        grep -Fxq "Verified $release $1 schema." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'clerk catalog dock.id:1,dock.label:2,load.id:1,load.dock_id:3,load.units:4'
    run depot example 0 'load|constraint|0|bin_key|u|t|UNIQUE (dock_id, "Bin code")'
    run depot alternative 0 'curator keys CHECK,FOREIGN KEY,PRIMARY KEY,PRIMARY KEY,UNIQUE,UNIQUE'
    run harbour partial 3 'Verified curator reconstruction.'
    run harbour link 1 'Schema mismatch'
    run depot default 1 'load|column|3|units|numeric(6,2)|f|'
    run depot visible 1 'curator visible copy dock.id:1,load.id:1'
done
