#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-routines.sql << 'SQL'$/,/^SQL$/p" fieldwork/routines.md | sed '1d;$d' > "$scratch/example"
sed -e 's/LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE/LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path=pg_catalog/' \
    -e 's/BEGIN RETURN \$1 \/ 2; END/SELECT div(\$1::numeric,2)::int/' \
    -e "s/format('SELECT seq,qty FROM desk.%I WHERE batch=\$1 ORDER BY seq', src)/'SELECT seq,qty FROM desk.' || quote_ident(src) || ' WHERE batch=\$1 ORDER BY seq'/" \
    -e 's/SELECT units FROM stock/SELECT units FROM desk.stock/' "$scratch/example" > "$scratch/alternative"
sed '/REVOKE ALL ON FUNCTION desk.balance/d' "$scratch/example" > "$scratch/public"
sed 's/STABLE/VOLATILE/' "$scratch/example" > "$scratch/volatile"
sed 's/PARALLEL SAFE/PARALLEL UNSAFE/' "$scratch/example" > "$scratch/unsafe"
sed 's/desk.%I/desk.%s/' "$scratch/example" > "$scratch/unquoted"
sed '/IF why/d' "$scratch/example" > "$scratch/swallow"
sed 's/affected=n/affected=1/' "$scratch/example" > "$scratch/count"
sed '/^    COMMIT;/d' "$scratch/example" > "$scratch/no-commit"
sed 's/^    COMMIT;/    ROLLBACK;/' "$scratch/example" > "$scratch/discard"
run() {
    status=0
    ./fieldwork/run.sh routines "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    for line in 'outsider 42501' 'read 42501' 'write 42501' 'safe count 10001' 'unsafe count 10001' \
        'function 2D000' 'block 1' 'wrapped 2D000' 'unrelated 23514' 'interrupted P0001' \
        '(1,1,,),(2,0,23514,enough),(3,1,,)' 'missing (1,0,,),(2,0,,),(3,0,,)' "Verified $release $1 routines."; do
        grep -Fxq "$line" "$scratch/log"
    done
}
for release in 17.12 18.7; do
    run harbour example 0 'durable 1=5,2=90'
    run depot example 0 'durable 1=0,2=90'
    run depot alternative 0 'snapshots 40|41'
    run harbour public 1 'Expected grants 0'
    run depot volatile 1 'owner processor|t|v|sql|t'
    run harbour unsafe 1 'pairs i|u|0|3|4'
    run depot unquoted 1 'interrupted 42601'
    run harbour swallow 1 'unrelated 00000'
    run depot count 1 'missing (1,1,,),(2,1,,),(3,1,,)'
    run harbour no-commit 1 'wrapped 00000'
    run depot discard 1 'durable 1=40,2=90'
done
