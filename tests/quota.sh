#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > pressure.sql << 'SQL'$/,/^SQL$/p" fieldwork/quota.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE FUNCTION pressure(int,int) RETURNS text LANGUAGE sql AS $$
    SELECT CASE WHEN $1::numeric / $2 > 0.25 THEN 'clear' ELSE 'fire' END
$$;
SQL
sed 's/<=/</' "$scratch/example" > "$scratch/late"
sed 's/4 \* free_kib <= capacity_kib/free_kib <= 2048/' "$scratch/example" > "$scratch/fixed"
run() {
    status=0
    ./fieldwork/run.sh quota "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Fxq "Verified $release $1 quota." "$scratch/log"
    grep -Fxq 'Monitoring offline. Sample missed.' "$scratch/log"
    awk -F'|' -v source="$1" '$1==source && $2=="resumed" && $3*4<=$4 {low=1}
        $1==source && $2=="recovered" && $3*4>$4 && low {ok=1} END {exit !ok}' "$scratch/log"
    [ "$(grep -E "^$1\|(fire|clear)$" "$scratch/log")" = "$1|clear
$1|fire
$1|clear" ]
}
for release in 17.12 18.7; do
    run table example 0 '53100: could not extend file'
    run temp alternative 0 'pgsql_tmp'
    run log example 0 '/quota/retained.log'
    run wal alternative 0 'automatic recovery in progress'
    for bad in fixed late; do
        run table "$bad" 1 'Expected an inclusive quarter-free threshold.'
    done
done
