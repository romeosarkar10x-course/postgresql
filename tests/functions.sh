#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-functions.sql << 'SQL'$/,/^SQL$/p" fieldwork/functions.md | sed '1d;$d' > "$scratch/example"
sed "s/right(label, 2)/substr(label, 3)/;s/label ~ .*/label SIMILAR TO '[A-Z]-[0-9]{2}';/" "$scratch/example" > "$scratch/alternative"
sed 's/NULLIF(crates, 0)/crates/' "$scratch/example" > "$scratch/zero"
sed 's/units \//units::numeric \//' "$scratch/example" > "$scratch/numeric"
sed 's/\^//;s/\$//' "$scratch/example" > "$scratch/partial"
sed 's/CREATE VIEW/CREATE TABLE/' "$scratch/example" > "$scratch/table"
sed 's/WHERE /WHERE id < 9 AND /' "$scratch/example" > "$scratch/fixed"
run() {
    status=0
    ./fieldwork/run.sh functions "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        for fixture in fieldwork/functions/*.case; do
            grep -Fxq "Checked $(basename "$fixture" .case)" "$scratch/log"
        done
        grep -Fxq 'empty NOT (SELECT true WHERE false) boolean|NULL' "$scratch/log"
        grep -Fxq 'boundary -5 / 2 integer|-2' "$scratch/log"
        grep -Fxq "rejected B'1' & B'01' 22026" "$scratch/log"
        grep -Fxq "boundary '[0,null]'::jsonb -> -1 jsonb|null" "$scratch/log"
        grep -Fxq 'rolled back ticket 1' "$scratch/log"
        grep -Fxq "boundary nextval('ticket') bigint|2" "$scratch/log"
        grep -Fxq "rejected nextval('ticket') 2200H" "$scratch/log"
        grep -Fxq "boundary '{[1,5)}'::int4multirange - '{[2,4)}'::int4multirange int4multirange|\"{[1,2),[4,5)}\"" "$scratch/log"
        grep -Fxq 'rejected percentile_disc(1.1) WITHIN GROUP (ORDER BY 2) 22003' "$scratch/log"
        grep -Fxq 'boundary lag(5, 1, 7) OVER () integer|7' "$scratch/log"
        grep -Fxq 'boundary (SELECT * FROM apply_units(ARRAY[0])) text|"DELETE"' "$scratch/log"
        grep -Fxq 'empty NULL::int = ALL (SELECT 1 WHERE false) boolean|true' "$scratch/log"
        grep -Fxq 'null ROW(1,NULL::int) < ROW(1,2) boolean|NULL' "$scratch/log"
        grep -Fxq 'rejected (SELECT count(*) FROM generate_series(1,3,0)) 22023' "$scratch/log"
        grep -Fxq "boundary pg_input_is_valid('32768','smallint') boolean|false" "$scratch/log"
        grep -Fxq "rejected set_config('statement_timeout','-1',true) 22023" "$scratch/log"
        grep -Fxq 'null (SELECT words FROM notes WHERE id=1) tsvector|""' "$scratch/log"
        grep -Fxq 'empty (SELECT count(*) FROM ddl_log) bigint|0' "$scratch/log"
        grep -Fxq 'boundary (SELECT frequency FROM pairs WHERE nulls[2]) double precision|0.5' "$scratch/log"
        grep -Fxq "rejected '1' + '2' 42725" "$scratch/log"
        grep -Fxq 'boundary round(12, 1) numeric|12.0' "$scratch/log"
        grep -Fxq 'boundary (SELECT amount FROM portions WHERE id=2) bigint|3' "$scratch/log"
        grep -Fxq 'rejected factorial(2.6) 42883' "$scratch/log"
        grep -Fxq 'boundary factorial(2.6::bigint) numeric|6' "$scratch/log"
        grep -Fxq 'rejected pair_exact(1,2.5) 42883' "$scratch/log"
        grep -Fxq 'boundary pair_wide(1,2.5) numeric[]|[1,2.5]' "$scratch/log"
        grep -Fxq 'boundary CASE WHEN true THEN 1 ELSE 2.5 END numeric|1' "$scratch/log"
        grep -Fxq 'rejected (SELECT NULL UNION SELECT NULL UNION SELECT 1) 42804' "$scratch/log"
        grep -Fxq 'updated packing 9|99|NULL' "$scratch/log"
        grep -Fxq "Verified $release $1 functions." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 '2|00|NULL'
    run depot example 0 'packing 2|90|-2'
    run depot alternative 0 '6|12|NULL'
    run harbour zero 1 'ERROR:  division by zero'
    run depot numeric 1 'report columns id integer,code text,share numeric'
    run depot partial 1 '3|1x|2'
    run depot table 1 'report kind r'
    run depot fixed 1 'Expected 9|99|NULL'
done
