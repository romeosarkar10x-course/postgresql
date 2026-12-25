#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-views.sql << 'SQL'$/,/^SQL$/p" fieldwork/views.md | sed '1d;$d' > "$scratch/example"
sed 's/>= 5/>= 12/;s/CASCADED/LOCAL/' "$scratch/example" > "$scratch/practice"
sed 's/SELECT \*/SELECT id,ready,units/g;s/WHERE ready/WHERE ready IS TRUE/;s/units >= 12/12 <= units/;s/(id)/(id, units)/' \
    "$scratch/practice" > "$scratch/alternative"
sed 's/WITH LOCAL CHECK OPTION//' "$scratch/practice" > "$scratch/unchecked"
sed 's/>= 12/> 12/' "$scratch/practice" > "$scratch/bound"
sed 's/FROM pending/FROM jobs WHERE ready AND/;s/AND WHERE/AND/' "$scratch/example" > "$scratch/flat"
sed 's/id, units FROM/id, units::bigint FROM/' "$scratch/practice" > "$scratch/wide"
sed 's/WITH NO DATA/WITH DATA/' "$scratch/practice" > "$scratch/populated"
sed 's/FROM queue/FROM jobs WHERE ready AND units >= 12/' "$scratch/practice" > "$scratch/bypass"
sed 's/UNIQUE INDEX/INDEX/' "$scratch/practice" > "$scratch/nonunique"
sed 's/(id);/(id) WHERE units > 0;/' "$scratch/practice" > "$scratch/partial"
sed 's/ CONCURRENTLY//' "$scratch/practice" > "$scratch/blocking"
sed '/^REFRESH/d' "$scratch/practice" > "$scratch/stale"
run() {
    status=0
    ./fieldwork/run.sh views "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        grep -Fxq 'unpopulated scan rejected 55000' "$scratch/log"
        grep -Fxq 'first concurrent refresh rejected 0A000' "$scratch/log"
        grep -Fxq 'below minimum rejected 44000' "$scratch/log"
        grep -Fxq 'small insert rejected 44000' "$scratch/log"
        grep -Fxq "live queue 1|$(($5 + 2))" "$scratch/log"
        grep -Fxq "stale board 1|$5" "$scratch/log"
        grep -Fxq 'ordinary refresh with reader rejected 55P03' "$scratch/log"
        grep -Fxq "new reader 1|$(($5 + 2))" "$scratch/log"
        grep -Fxq 'drop queue rejected 2BP01' "$scratch/log"
        grep -Fxq 'cascade queue t|t|3' "$scratch/log"
        grep -Fxq 'cascade pending t|t|t|4' "$scratch/log"
        grep -Fxq "Verified $release $1 views." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'leave pending rejected 44000' 5
    run depot example 1 'queue|YES|CASCADED'
    run depot unchecked 1 'queue|YES|NONE'
    run depot bound 1 'Expected {1,2}|{1}'
    run harbour flat 1 'cascade pending t|f|f|4'
    run depot wide 1 'columns board|id integer,units bigint'
    run depot populated 1 'stored report m|t'
    run depot bypass 1 'Expected 2BP01'
    run depot nonunique 3 'cannot refresh materialized view'
    run depot partial 3 'cannot refresh materialized view'
    run depot blocking 3 'lock timeout'
    run depot stale 1 'new reader 1|12'
    run depot alternative 0 'leave pending f|0' 12
    run depot practice 0 'leave pending f|0' 12
done
