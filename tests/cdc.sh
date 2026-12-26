#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
sed -n "/^cat > offset.sql << 'SQL'$/,/^SQL$/p" fieldwork/cdc.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE FUNCTION should_apply(pg_lsn,pg_lsn) RETURNS boolean LANGUAGE sql AS $$
    SELECT coalesce($1 < $2,true)
$$;
SQL
sed 's/> saved/>= saved/' "$scratch/example" > "$scratch/equality"
sed 's/incoming > saved/incoming::text > saved::text/' "$scratch/example" > "$scratch/text"
sed 's/saved IS NULL OR //' "$scratch/example" > "$scratch/null"
check() {
    echo "$release $site $1 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$2" ] || {
        cat "$log"
        exit 1
    }
}
run() {
    status=0
    ./fieldwork/run.sh cdc "$release" "$site" "$scratch/$1" > "$log" 2>&1 || status=$?
    check "$1" "$2"
    if [ "$status" = 1 ]; then
        grep -Fxq 'Incorrect commit decision.' "$log"
        return
    fi
    initial=$(sed -n 's/^interrupted=\([^ ]*\) visible=0 offset=null$/\1/p' "$log")
    next=$(sed -n 's/^applied=\([^ ]*\) amounts=11,12$/\1/p' "$log")
    [ -n "$initial" ] && [ -n "$next" ] && [ "$initial" != "$next" ] || exit 1
    grep -Fxq "applied=$initial amounts=$amount,9" "$log"
    grep -Fxq "duplicate=$initial skipped=2" "$log"
    for lsn in "$initial" "$next"; do grep -Fxq "confirmed=$lsn origin=$lsn" "$log"; done
    grep -Fxq 'initial=1 hidden=2 private=local partition=early' "$log"
    grep -Fq 'replica identity' "$log"
    grep -Fxq 'identity=restored removed=1 admitted=2 amount=21' "$log"
    grep -Fq 'missing replicated column' "$log"
    grep -Fxq 'schema=repaired id=3 partition=late' "$log"
    case "$release" in
        17.12) grep -Fq 'duplicate key value violates unique constraint' "$log" ;;
        18.7) grep -Fq 'conflict=insert_exists' "$log" ;;
    esac
    for row in '2|1|21|2' '3|1|30|3' '4|1|40|4'; do grep -Fxq "$row" "$log"; done
    grep -Fxq "Verified $release $site conflict=999 replayed=40 sequence=1->5." "$log"
}
for release in 17.12 18.7; do
    site=harbour amount=35
    for bad in equality text null; do run "$bad" 1; done
    status=0
    DRILL_TIMEOUT=1 ./fieldwork/run.sh cdc "$release" "$site" "$scratch/example" > "$log" 2>&1 || status=$?
    check timeout 124
    ./fieldwork/run.sh cdc "$release" "$site" "$scratch/example" > "$log" 2>&1 &
    runner=$!
    for attempt in $(seq 1 100); do
        if grep -q '^interrupted=' "$log"; then break; fi
        sleep .1
    done
    kill -TERM "$runner" || {
        cat "$log"
        exit 1
    }
    status=0
    wait "$runner" || status=$?
    check interrupt 143
    grep -q '^interrupted=' "$log"
    run example 0
    run example 0
    site=depot amount=92
    run alternative 0
done
