#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
sed -n "/^cat > route.sql << 'SQL'$/,/^SQL$/p" fieldwork/quorum.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE FUNCTION route(pg_lsn,pg_lsn,pg_lsn) RETURNS text LANGUAGE sql AS $$
    SELECT coalesce((SELECT 'leaf' WHERE $1 <= $2), (SELECT 'relay' WHERE $1 <= $3), 'primary')
$$;
SQL
sed 's/>=/>/g' "$scratch/example" > "$scratch/equality"
sed 's/leaf >= required/leaf::text >= required::text/' "$scratch/example" > "$scratch/text"
sed 's/leaf >= required/true/' "$scratch/example" > "$scratch/stale"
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
    ./fieldwork/run.sh quorum "$release" "$site" "$scratch/$1" > "$log" 2>&1 || status=$?
    check "$1" "$2"
    if [ "$status" = 1 ]; then
        grep -Fxq 'Incorrect replay route.' "$log"
        return
    fi
    grep -Fxq 'feedback=off conflicts=1 dead=0' "$log"
    grep -Eq "^feedback=on xmin=[0-9]+ dead=$n bytes=[1-9][0-9]* released_dead=0$" "$log"
    for id in 1 3; do grep -Fxq "waiting=$id SyncRep west_applied=true" "$log"; done
    for mode in 1:FIRST1 2:ANY1 3:ANY2 4:local; do
        grep -Eq "^ack=${mode%:*} mode=${mode#*:} commit_ms=[0-9]+[.][0-9]+$" "$log"
    done
    awk '/^ack=[13] / {split($3, timing, "="); if (timing[2]+0 < 200) exit 1}' "$log"
    lsn='[0-9A-F]+/[0-9A-F]+'
    for target in primary relay leaf; do
        grep -Eq "^required=$lsn relay=$lsn leaf=$lsn leaf_received=$lsn route=$target$" "$log"
    done
    grep -Fxq "Verified $release $site west=1,2,3 missing=4." "$log"
}
for release in 17.12 18.7; do
    site=harbour n=500
    for bad in equality text stale; do run "$bad" 1; done
    status=0
    DRILL_TIMEOUT=1 ./fieldwork/run.sh quorum "$release" "$site" "$scratch/example" > "$log" 2>&1 || status=$?
    check timeout 124
    ./fieldwork/run.sh quorum "$release" "$site" "$scratch/example" > "$log" 2>&1 &
    runner=$!
    for attempt in $(seq 1 100); do
        if grep -q '^feedback=off' "$log"; then break; fi
        sleep .1
    done
    kill -TERM "$runner"
    status=0
    wait "$runner" || status=$?
    check interrupt 143
    grep -q '^feedback=off' "$log"
    run example 0
    run example 0
    site=depot n=1200
    run alternative 0
done
