#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-indexes.sql << 'SQL'$/,/^SQL$/p" fieldwork/indexes.md | sed '1d;$d' > "$scratch/example"
sed -E 's/ [a-z0-9_]+_ops\)/)/g;s/pages_per_range=4/pages_per_range=16/' "$scratch/example" > "$scratch/alternative"
sed 's/USING btree/USING hash/' "$scratch/example" > "$scratch/method"
sed 's/quad_point_ops/kd_point_ops/' "$scratch/example" > "$scratch/class"
cp "$scratch/example" "$scratch/changed"
echo 'UPDATE sample_gin SET id=-1 WHERE id=17;' >> "$scratch/changed"
run() {
    status=0
    ./fieldwork/run.sh indexes "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    if [ -z "$name" ] || [ -n "$(docker ps -aq --filter "name=^/$name$")" ] || [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        grep -Eq 'bare index bytes 0 insert WAL bytes [1-9][0-9]* delta 0$' "$scratch/log"
        for method in btree hash gist spgist gin brin; do
            case "$method" in hash) rows=1 ;; gin) rows=30 ;; *) rows=20 ;; esac
            grep -Fq " $method planner " "$scratch/log"
            grep -Eq " $method [a-z0-9_]+_ops .*Scan condition " "$scratch/log"
            grep -Fq " $method matched Seq Scan rows $rows " "$scratch/log"
            grep -Eq " $method index bytes [1-9][0-9]* insert WAL bytes [1-9][0-9]* delta -?[0-9]+$" "$scratch/log"
        done
        grep -Fxq "Verified $release $1 indexes." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 'brin int4_minmax_ops Bitmap Index Scan'
    ordered=$(awk '/brin matched/ {print $10}' "$scratch/log")
    run depot example 0 'brin int4_minmax_ops Bitmap Index Scan'
    awk -v ordered="$ordered" '/brin matched/ {exit !($10+0 > ordered+0)}' "$scratch/log"
    run depot alternative 0 'spgist quad_point_ops'
    run harbour method 3 'Expected one btree index using int4_ops'
    run depot class 3 'Expected one spgist index using quad_point_ops'
    run harbour changed 3 'Scan mismatch on sample_gin'
done
