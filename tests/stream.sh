#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-stream.sql << 'SQL'$/,/^SQL$/p" fieldwork/stream.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE FUNCTION eligible(pg_lsn,pg_lsn) RETURNS boolean LANGUAGE sql AS $$
    SELECT ($1 - $2 >= 0) IS TRUE
$$;
SQL
sed 's/>=/>/' "$scratch/example" > "$scratch/equality"
sed 's/coalesce(replayed >= required, false)/replayed >= required/' "$scratch/example" > "$scratch/unknown"
sed 's/replayed >= required/replayed::text >= required::text/' "$scratch/example" > "$scratch/text"
sed 's/replayed >= required/true/' "$scratch/example" > "$scratch/stale"
run() {
    status=0
    ./fieldwork/run.sh stream "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Fxq 'Received the commit but still reading 1 on standby.' "$scratch/log"
    for port in 5432 5433; do grep -q "port $port units $5$" "$scratch/log"; done
    grep -Fxq "Snapshot held 1 through replay, released to $5." "$scratch/log"
    for mib in 0 16 32 48; do grep -q "^ClientWrite after $mib MiB," "$scratch/log"; done
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour disconnect cleanup and complete 128 MiB retry." 7
    run depot alternative 0 "Verified $release depot disconnect cleanup and complete 128 MiB retry." 19
    for bad in equality unknown text stale; do
        run harbour "$bad" 1 'Expected inclusive LSN comparison with unknown positions denied.'
    done
done
