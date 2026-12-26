#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
archives=$(realpath "${1:?language archive directory}")
mkdir "$scratch/damaged"
while read -r hash file; do
    cp "$archives/$file" "$scratch/damaged/$file"
done < fieldwork/languages.sha256
bad=$(awk '/postgresql-pltcl-17_/ {print $2}' fieldwork/languages.sha256)
printf damaged >> "$scratch/damaged/$bad"
if LC_ALL=C sh fieldwork/build-languages.sh "$scratch/damaged" > "$scratch/log" 2>&1; then exit 1; fi
grep -Fx "$bad: FAILED" "$scratch/log"
sed -n "/^cat > harbour-languages.sql << 'SQL'$/,/^SQL$/p" fieldwork/languages.md | sed '1d;$d' > "$scratch/example"
sed -e 's/n::bigint/CAST(n AS bigint)/' -e 's/\$1 \* 100 + 7/7 + 100 * $1/' \
    -e 's/\$n \* 100 + 7/7 + 100 * $n/' -e 's/n \* 100 + 7/7 + 100 * n/' "$scratch/example" > "$scratch/alternative"
sed 's/n::bigint/n/' "$scratch/example" > "$scratch/overflow"
sed 's/return_null/return 0/' "$scratch/example" > "$scratch/null"
sed 's/unless defined/unless/' "$scratch/example" > "$scratch/zero"
sed 's/plpy.error("negative units")/return None/' "$scratch/example" > "$scratch/silent"
sed 's/FROM PUBLIC/FROM visitor/' "$scratch/example" > "$scratch/public"
sed 's/TO clerk/TO maker/' "$scratch/example" > "$scratch/grant"
sed 's/LANGUAGE plpython3u/SECURITY DEFINER LANGUAGE plpython3u/' "$scratch/example" > "$scratch/owner"
run() {
    status=0
    ./fieldwork/run.sh languages "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    for line in 'file sample' 'permission denied for function pg_read_file' 'invalid command name "open"' \
        'trapped by operation mask' 'permission denied for language plpython3u' 'opening 0' 'closing 16' \
        'P0001: negative units' 'XX000: plpy.Error: negative units' "Verified $release $1 languages."; do
        grep -Fq "$line" "$scratch/log"
    done
    [ "$(grep -Fc '38000: negative units' "$scratch/log")" = 2 ]
    [ "$(grep -Fc 'permission denied for function charge_' "$scratch/log")" = 4 ]
}
for release in 17.12 18.7; do
    run harbour example 0 '(plpgsql,12,1207)'
    run depot example 0 '(plperl,307,30707)'
    run depot alternative 0 '(plpython3u,307,30707)'
    run harbour overflow 1 'integer out of range'
    run depot null 1 'receipts (pltcl,,0)'
    run harbour zero 1 '(plperl,0,)'
    run depot silent 1 'Unexpected success for clerk'
    run harbour public 1 'access t|t'
    run depot grant 1 'access f|t'
    run harbour owner 1 'contract plpython3u|bigint|t|f|f'
done
