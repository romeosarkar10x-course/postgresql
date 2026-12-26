#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
sed -n "/^cat > alert.sql << 'SQL'$/,/^SQL$/p" fieldwork/slots.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE FUNCTION alert(bigint) RETURNS text LANGUAGE sql AS $$
    SELECT CASE WHEN $1 > 32*1024*1024 THEN 'clear' WHEN $1 > 0 THEN 'warn'
                WHEN $1 <= 0 THEN 'critical' ELSE 'lost' END
$$;
SQL
sed 's/<= 33554432/< 33554432/' "$scratch/example" > "$scratch/boundary"
sed 's/<= 0/< 0/' "$scratch/example" > "$scratch/zero"
sed "s/'lost'/'clear'/" "$scratch/example" > "$scratch/null"
run() {
    status=0
    ./fieldwork/run.sh slots "$release" "$1" "$scratch/$2" > "$log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$3" ] || {
        cat "$log"
        exit 1
    }
    if [ "$status" = 1 ]; then
        grep -Fxq 'Incorrect slot alert.' "$log"
        return
    fi
    awk -F '[ =]' '
        /^clear / {initial=$13}
        /^warn / {free=$13}
        /^used_delta_kib=/ {
            rate=(initial-free)*1e9/$4
            error=free/rate-$8
            ok=($2==initial-free && rate>0 && rate-$6<.001 && $6-rate<.001 && error<.000001 && error>-.000001)
        }
        END {exit !ok}' "$log"
    for level in clear warn critical; do
        grep -Eq "^$level restart=[0-9A-F]+/[0-9A-F]+ catalog=$catalog age=$age retained_bytes=[0-9]+ safe_bytes=-?[0-9]+ free_kib=[1-9][0-9]* alert=$level$" "$log"
    done
    grep -Fxq 'checkpoint status=lost reason=wal_removed' "$log"
    grep -Fxq "Verified $release $1 $result." "$log"
}
for release in 17.12 18.7; do
    for bad in boundary zero null; do run physical "$bad" 1; done
    catalog=none age=0 result='receipts=1,2,3,4 missing=none'
    run physical example 0
    run physical alternative 0
    catalog='[1-9][0-9]*' age='[0-9]+' result='receipts=1,4 missing=2,3'
    run logical example 0
    run logical alternative 0
done
