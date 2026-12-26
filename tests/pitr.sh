#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > repair.sql << 'SQL'$/,/^SQL$/p" fieldwork/pitr.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE VIEW repair AS
SELECT * FROM saved WHERE id NOT IN (SELECT id FROM cancelled UNION SELECT id FROM receipts WHERE cents>0);
SQL
echo 'CREATE VIEW repair AS TABLE saved;' > "$scratch/all"
sed 's/ OR r.cents=0//' "$scratch/example" > "$scratch/missing"
sed 's/WHERE (r.id IS NULL OR r.cents=0)/WHERE true/' "$scratch/example" > "$scratch/stale"
sed 's/AND NOT EXISTS.*/;/' "$scratch/example" > "$scratch/revive"
run() {
    status=0
    ./fieldwork/run.sh pitr "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$3" ] || {
        cat "$scratch/log"
        exit 1
    }
    grep -q '^backup successfully verified' "$scratch/log"
    grep -Eq "^fault=$1 target=[A-F0-9]+/[A-F0-9]+ affected=$n$" "$scratch/log"
    grep -Fq "recovery stopping at restore point \"before_$1\"" "$scratch/log"
    if [ "$1" = delete ]; then grep -Eq '^standby replayed through .+ rows=0$' "$scratch/log"; fi
    if [ "$status" = 1 ]; then
        grep -Fxq 'Unsafe repair set.' "$scratch/log"
        if grep -q '^Verified' "$scratch/log"; then exit 1; fi
        return 0
    fi
    grep -Eq '^lost_orders=0 loss_window_ms=0 RPO=met elapsed_ms=[1-9][0-9]* RTO=met$' "$scratch/log"
    grep -Fxq 'Synthetic missing sale detected at 5001 ms.' "$scratch/log"
    grep -Fxq "Verified $release $1 PITR." "$scratch/log"
}
for release in 17.12 18.7; do
    n=100
    if [ "$release" = 18.7 ]; then n=157; fi
    for event in table truncate update delete database; do run "$event" example 0; done
    run update alternative 0
    run database all 1
    run update missing 1
    run truncate stale 1
    run delete revive 1
done
