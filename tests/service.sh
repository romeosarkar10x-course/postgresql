#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-service.sql << 'SQL'$/,/^SQL$/p" fieldwork/service.md | sed '1d;$d' > "$scratch/example"
echo 'CREATE VIEW dispatch AS SELECT id,note,amount,booked FROM tickets WHERE ready IS TRUE;' > "$scratch/alternative"
sed 's/ WHERE ready//' "$scratch/example" > "$scratch/early"
sed 's/CREATE VIEW/CREATE TABLE/' "$scratch/example" > "$scratch/stale"
sed 's/amount/amount::float8 AS amount/' "$scratch/example" > "$scratch/rounded"
sed 's/booked/booked::timestamptz(3) AS booked/' "$scratch/example" > "$scratch/millis"
run() {
    status=0
    ./fieldwork/run.sh service "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Fxq "migrations 2 then 0, rollback 5, commit 4, published $5, loop $(($5 + 1)), view 1" "$scratch/log"
    grep -Fxq "3 ordinary, 53300, admin admitted, queue 1, 503 full, 503 expired, 504 57014, recovered" "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour service." 3
    run depot alternative 0 "Verified $release depot service." 8
    for error in early stale rounded millis; do
        run harbour "$error" 1 'Expected only ready tickets with exact values.'
    done
done
