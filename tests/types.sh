#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-types.sql << 'SQL'$/,/^SQL$/p" fieldwork/types.md | sed '1d;$d' > "$scratch/example"
sed "s/WHERE .*/WHERE reading NOT IN ('-Infinity','Infinity','NaN');/" "$scratch/example" > "$scratch/alternative"
sed "s/reading > '-Infinity' AND //" "$scratch/example" > "$scratch/unbounded"
sed 's/numeric(5,2)/numeric/' "$scratch/example" > "$scratch/wide"
sed 's/amount::money/trunc(amount,2)::money/' "$scratch/example" > "$scratch/truncated"
sed 's/CREATE VIEW/CREATE TABLE/' "$scratch/example" > "$scratch/table"
sed 's/WHERE /WHERE id < 8 AND /' "$scratch/example" > "$scratch/fixed"
run() {
    status=0
    ./fieldwork/run.sh types "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        for fixture in fieldwork/types/*.case; do
            grep -Fxq "Checked $(basename "$fixture" .case)" "$scratch/log"
        done
        grep -Fxq 'integer addition rejected 22003' "$scratch/log"
        grep -Fxq 'fractional integer text rejected 22P02' "$scratch/log"
        grep -Fxq 'signed ties 1.01|-1.01|999.99' "$scratch/log"
        grep -Fxq 'rounded negative overflow rejected 22003' "$scratch/log"
        grep -Fxq 'money display $1,234.57|-$1.01' "$scratch/log"
        grep -Fxq 'money overflow rejected 22003' "$scratch/log"
        grep -Fxq 'NaN comparisons t|t' "$scratch/log"
        grep -Fxq 'float zero divisor rejected 22012' "$scratch/log"
        grep -Fxq 'binary octets 0|2|255' "$scratch/log"
        grep -Fxq 'odd hex length rejected 22023' "$scratch/log"
        grep -Fxq 'bit casts 100|101|1|0' "$scratch/log"
        grep -Fxq 'short fixed bits rejected 22026' "$scratch/log"
        grep -Fxq 'unknown truth t|f|t|f' "$scratch/log"
        grep -Fxq 'ambiguous Boolean rejected 22P02' "$scratch/log"
        grep -Fxq 'character width 1|2|4' "$scratch/log"
        grep -Fxq 'character overflow rejected 22001' "$scratch/log"
        grep -Fxq 'timestamp offsets t|2023-12-31 22:00:00' "$scratch/log"
        grep -Fxq 'missing leap day rejected 22008' "$scratch/log"
        grep -Fxq 'shape edges t|f|t|t' "$scratch/log"
        grep -Fxq 'coincident line points rejected 22P02' "$scratch/log"
        grep -Fxq 'spring clock change 2024-03-10 12:00:00-04|2024-03-10 13:00:00-04' "$scratch/log"
        grep -Fxq 'interval month overflow rejected 22015' "$scratch/log"
        grep -Fxq 'host bits 192.0.2.255/24|192.0.2.0/24|t|f' "$scratch/log"
        grep -Fxq 'CIDR host bits rejected 22P02' "$scratch/log"
        grep -Fxq 'canonical UUID a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11' "$scratch/log"
        grep -Fxq 'short UUID rejected 22P02' "$scratch/log"
        grep -Fxq 'XML roots t|f|f' "$scratch/log"
        grep -Fxq 'multiple XML roots rejected 2200M' "$scratch/log"
        grep -Fxq 'array edges 0|4|t|0' "$scratch/log"
        grep -Fxq 'ragged array rejected 2202E' "$scratch/log"
        grep -Fxq 'enum order t' "$scratch/log"
        grep -Fxq 'enum case rejected 22P02' "$scratch/log"
        grep -Fxq 'JSON null f|t|t' "$scratch/log"
        grep -Fxq 'JSON trailing comma rejected 22P02' "$scratch/log"
        grep -Fxq 'JSONB zero byte rejected 22P05' "$scratch/log"
        grep -Fxq 'path bounds 5|t' "$scratch/log"
        grep -Fxq 'strict path rejected 22033' "$scratch/log"
        grep -Fxq 'OID boundaries 4294967295|t|t' "$scratch/log"
        grep -Fxq 'OID overflow rejected 22003' "$scratch/log"
        grep -Fxq 'WAL carry 1/0|1' "$scratch/log"
        grep -Fxq 'wide WAL offset rejected 22P02' "$scratch/log"
        grep -Fxq 'resolved type integer[]|record' "$scratch/log"
        grep -Fxq 'polymorphic column rejected 42P16' "$scratch/log"
        grep -Fxq 'record column rejected 42P16' "$scratch/log"
        grep -Fxq 'trigger column rejected 42P16' "$scratch/log"
        grep -Fxq 'serial widths 32767|1|1|smallint|integer|bigint' "$scratch/log"
        grep -Fxq 'serial exhaustion rejected 2200H' "$scratch/log"
        grep -Fxq 'search positions t|t|f' "$scratch/log"
        grep -Fxq 'unfinished query rejected 42601' "$scratch/log"
        grep -Fxq 'domain limit 0|100|t' "$scratch/log"
        grep -Fxq 'domain overflow rejected 23514' "$scratch/log"
        grep -Fxq 'snapshot visibility t|f|t|f' "$scratch/log"
        grep -Fxq 'snapshot upper bound rejected 22P02' "$scratch/log"
        grep -Fxq 'range bounds empty|[2,3)|t' "$scratch/log"
        grep -Fxq 'reversed range rejected 22000' "$scratch/log"
        grep -Fxq 'multirange gaps {[1,4),[5,6)}' "$scratch/log"
        grep -Fxq 'invalid multirange rejected 22000' "$scratch/log"
        grep -Fxq 'composite fields t|t' "$scratch/log"
        grep -Fxq 'missing field rejected 22P02' "$scratch/log"
        grep -Fxq "Verified $release $1 types." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 '2|-1.01|-1.01'
    run depot example 0 '4|-2.68|-2.68'
    run depot alternative 0 '3|0.01|0.01'
    run depot unbounded 1 '6|3.00|3.00'
    run depot table 1 'report kind r'
    run depot fixed 1 'Expected 8|-0.01|-0.01'
    run depot wide 1 'report types integer,numeric,money'
    run depot truncated 1 '4|-2.68|-2.67'
done
