#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-outbox.sql << 'SQL'$/,/^SQL$/p" fieldwork/outbox.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE FUNCTION receive(int,int) RETURNS void LANGUAGE sql AS $$
    WITH accepted AS (INSERT INTO receipts VALUES ($1,$2) ON CONFLICT DO NOTHING RETURNING units)
    UPDATE stock SET units=stock.units+accepted.units FROM accepted
$$;
SQL
sed 's/IF FOUND THEN/IF TRUE THEN/' "$scratch/example" > "$scratch/double"
sed 's/IF FOUND THEN/IF FALSE THEN/' "$scratch/example" > "$scratch/missing"
sed 's/VALUES ($1,$2)/VALUES ($1,$2+1)/' "$scratch/example" > "$scratch/wrong"
sed 's/units=units+/units=/' "$scratch/example" > "$scratch/replace"
run() {
    status=0
    ./fieldwork/run.sh outbox "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Fxq "publish rival skipped lock" "$scratch/log"
    grep -Fxq "consume rival claimed duplicate" "$scratch/log"
    for stage in publish consume; do
        grep -Fxq "$stage SIGKILL before commit 1 1" "$scratch/log"
        grep -Fxq "$stage SIGKILL after commit 1 2" "$scratch/log"
    done
    grep -Fxq "invalid units 2 1 ready" "$scratch/log"
    grep -Fxq "invalid units 2 2 dead" "$scratch/log"
    grep -Fxq "stale consume 3 1" "$scratch/log"
    grep -Fxq "credited 1,3 stock $5" "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour outbox after crash recovery." 8
    run depot alternative 0 "Verified $release depot outbox after crash recovery." 13
    run harbour double 1 'Expected one credit per event.'
    run harbour missing 1 'Expected one credit per event.'
    run harbour wrong 1 'Expected exact receipts.'
    run harbour replace 1 'Expected one credit per event.'
done
