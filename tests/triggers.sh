#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-triggers.sql << 'SQL'$/,/^SQL$/p" fieldwork/triggers.md | sed '1d;$d' > "$scratch/example"
sed -e 's/NEW.id > 0/pg_trigger_depth() = 1 AND NEW.id > 0/' \
    -e 's/SELECT count(\*) INTO total FROM changed/total := (SELECT count(id) FROM original)/' \
    -e "s/INSERT INTO ddl SELECT TG_TAG/INSERT INTO ddl SELECT command_tag/" "$scratch/example" > "$scratch/alternative"
sed 's/NEW.units);$/NEW.units + 1);/' "$scratch/example" > "$scratch/raw"
sed -e '/^CREATE TRIGGER z_add/d' -e 's/adjust(2,0)/adjust(2,1)/' "$scratch/example" > "$scratch/combined"
sed 's/z_add/a_add/' "$scratch/example" > "$scratch/order"
sed 's/NEW.id > 0/NEW.id > 1/' "$scratch/example" > "$scratch/skip"
sed 's/ FROM original/ FROM changed/' "$scratch/example" > "$scratch/prior"
sed 's/INITIALLY DEFERRED/INITIALLY IMMEDIATE/' "$scratch/example" > "$scratch/early"
sed "s/WHEN TAG IN ('CREATE TABLE')//" "$scratch/example" > "$scratch/ddl"
sed '/PERFORM pg_notify/d' "$scratch/example" > "$scratch/silent"
sed '/SELECT count(\*) INTO total/a\    IF total = 0 THEN RETURN NULL; END IF;' "$scratch/example" > "$scratch/empty"
run() {
    status=0
    ./fieldwork/run.sh triggers "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    for line in 'recursion (-2,2),(-1,2),(1,1),(2,1)' 'tentative CREATE TABLE|public.abandoned' \
        'ddl CREATE TABLE|public.kept' 'cancelled -' 'received alert=2' 'received alert=0' 'empty 0|0|0' \
        'received alert=live' "Verified $release $1 triggers."; do
        grep -Fxq "$line" "$scratch/log"
    done
    [ "$(grep -Fxc 'pending 1|0' "$scratch/log")" = 2 ]
    [ "$(grep -Fxc 'received dispatch' "$scratch/log")" = 2 ]
}
for release in 17.12 18.7; do
    run harbour example 0 'bulk 2|16|19'
    run depot example 0 'bulk 2|22|25'
    run depot alternative 0 'deferred (1,16),(2,9)'
    run harbour raw 1 'Expected raw (-2,0),(-1,0),(1,2),(2,5)'
    run depot order 1 'normalized (-2,2),(-1,2),(1,16),(2,8)'
    run harbour skip 1 'raw (-2,0),(1,2),(2,5)'
    run depot prior 1 'bulk 2|25|25'
    run harbour early 1 'structure 2|1|0'
    run depot combined 1 'structure 1|1|1'
    run depot ddl 1 'Expected ddl CREATE TABLE|public.kept'
    run harbour silent 1 'Expected reply alert=2'
    run depot empty 1 'Expected reply 2'
done
