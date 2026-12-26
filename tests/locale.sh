#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-locale.sql << 'SQL'$/,/^SQL$/p" fieldwork/locale.md | sed '1d;$d' > "$scratch/example"
sed 's/count(\*) > 1/min(id) <> max(id)/' "$scratch/example" > "$scratch/alternative"
sed 's/COLLATE directory/COLLATE byte_order/' "$scratch/example" > "$scratch/bytes"
sed '/WHERE/d' "$scratch/example" > "$scratch/nulls"
sed 's/WHERE /WHERE id < 10 AND /' "$scratch/example" > "$scratch/fixed"
sed 's/CREATE VIEW/CREATE TABLE/' "$scratch/example" > "$scratch/table"
run() {
    status=0
    ./fieldwork/run.sh locale "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    if [ -z "$name" ] || [ -n "$(docker ps -aq --filter "name=^/$name$")" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        for fixture in fieldwork/locale/*.case; do
            grep -Fxq "Checked $(basename "$fixture" .case)" "$scratch/log"
        done
        grep -Fxq 'normalization 1|2|f|f|t|t|①|1' "$scratch/log"
        grep -Fxq 'stored UTF8|636166c3a9' "$scratch/log"
        grep -Fxq 'returned 636166e9' "$scratch/log"
        grep -Fxq 'rejected invalid input 22021' "$scratch/log"
        grep -Fxq 'rejected unrepresentable output 22P05' "$scratch/log"
        grep -Fxq 'sorting Apfel,Zug,Öl|Apfel,Öl,Zug' "$scratch/log"
        grep -Fxq 'directory|i|f|f|t' "$scratch/log"
        grep -Fxq 'rejected migration 23505' "$scratch/log"
        grep -Fxq 'rebuilt directory|directory|t|t' "$scratch/log"
        grep -Fxq 'plan Index Scan|places_label_key|t|t' "$scratch/log"
        grep -Fxq 'rejected duplicate 23505' "$scratch/log"
        grep -Fxq 'session rendering 2024-07-01 12:00:00+00' "$scratch/log"
        grep -Fxq '2024-07-01 08:00:00-04' "$scratch/log"
        grep -Fxq '2024-07-01 17:30:00+05:30' "$scratch/log"
        grep -Fxq 'zone conversion 2024-07-01 12:00:00+00|timestamp with time zone|2024-07-01 17:30:00|timestamp without time zone' "$scratch/log"
        grep -Fxq 'rejected unknown zone 22023' "$scratch/log"
        grep -Fxq 'repeat default|2024-11-03 06:30:00+00|2024-11-03 01:30:00' "$scratch/log"
        grep -Fxq 'gap default|2024-03-10 07:30:00+00|2024-03-10 03:30:00' "$scratch/log"
        grep -Fxq 'updated collisions {10,12}' "$scratch/log"
        case "$release" in
            17.12) grep -Fxq 'rejected casefold 42883' "$scratch/log" ;;
            18.7) grep -Fxq 'casefold strasse|straße' "$scratch/log" ;;
        esac
        grep -Fxq "Verified $release $1 locale." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'collisions {1,3}'
    run depot example 0 'collisions {1,5,7}'
    run depot alternative 0 '{2,4}'
    run harbour bytes 1 'Expected {1,3}'
    run depot nulls 1 '{3,6}'
    run depot fixed 1 'Expected {10,12}'
    run depot table 1 'report kind r'
done
