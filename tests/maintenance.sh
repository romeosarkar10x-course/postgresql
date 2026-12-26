#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-maintenance.sql << 'SQL'$/,/^SQL$/p" fieldwork/maintenance.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
ALTER TABLE parcels SET (autovacuum_vacuum_scale_factor=0.0);
ALTER TABLE parcels SET (autovacuum_vacuum_threshold=:threshold);
CREATE FUNCTION warning(int,int) RETURNS text LANGUAGE sql AS $$
    SELECT (ARRAY['ok','xid','mxid','both'])[1+($1>=180000000)::int+2*($2>=360000000)::int]
$$;
SQL
sed 's/factor = 0/factor = 0.1/' "$scratch/example" > "$scratch/scale"
sed 's/:threshold/80/' "$scratch/example" > "$scratch/fixed"
sed 's/>=/>/g' "$scratch/example" > "$scratch/late"
sed "s/'both'/'xid'/" "$scratch/example" > "$scratch/single"
run() {
    status=0
    ./fieldwork/run.sh maintenance "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -q "^pinned|$5|" "$scratch/log"
    grep -Fxq "Old snapshot retained $6 rows across delete. Fresh reader saw $(($6 - $5))." "$scratch/log"
    grep -q '^freeze|' "$scratch/log"
    grep -q '^released|0|' "$scratch/log"
    for op in vacuum analyze cluster full reindex; do
        awk -F'|' -v op="$op" '$1==op && NF==10 && $3>0 && $4>=$3 {ok=1} END {exit !ok}' "$scratch/log"
    done
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour maintenance." 81 60000
    run depot alternative 0 "Verified $release depot maintenance." 161 80000
    for bad in fixed scale; do
        run depot "$bad" 1 'Expected a fixed per-table vacuum threshold.'
    done
    for bad in late single; do
        run harbour "$bad" 1 'Expected both independent age warnings at their inclusive boundaries.'
    done
done
