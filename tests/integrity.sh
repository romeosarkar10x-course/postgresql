#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > decision.sql << 'SQL'$/,/^SQL$/p" fieldwork/integrity.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE VIEW decision AS SELECT 'rebuild' AS action FROM evidence WHERE index_failed
UNION ALL SELECT 'restore' FROM evidence WHERE heap_failed;
SQL
for action in rebuild restore; do
    echo "CREATE VIEW decision AS SELECT '$action' AS action;" > "$scratch/$action"
done
run() {
    status=0
    ./fieldwork/run.sh integrity "$release" "$fault" "$scratch/$1" > "$scratch/log" 2>&1 || status=$?
    echo "$release $fault $1 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$2" ] || {
        cat "$scratch/log"
        exit 1
    }
    grep -Fxq "baseline amcheck=clean pg_amcheck=clean exact_receipts=$n" "$scratch/log"
    grep -Eq '^Bad checksums: +1$' "$scratch/log"
    path=$(sed -n "s/.*$fault=\([^ ]*\).*/\1/p" "$scratch/log")
    grep -Fq "data/$path\", block $block:" "$scratch/log"
    for tool in amcheck pg_amcheck; do
        grep -Fxq "$tool $fault failed=true" "$scratch/log"
        grep -Fxq "$tool $other failed=false" "$scratch/log"
    done
    if [ "$status" = 1 ]; then
        grep -Fxq 'Incorrect repair decision.' "$scratch/log"
        if grep -Eq '^(Verified|repaired)' "$scratch/log"; then exit 1; fi
        return 0
    fi
    grep -Fxq "repaired amcheck=clean pg_amcheck=clean exact_receipts=$n" "$scratch/log"
    [ "$(grep -Ec '^Bad checksums: +0$' "$scratch/log")" = "$clean" ]
    grep -Fxq "Verified $release $fault repair=$action." "$scratch/log"
}
for release in 17.12 18.7; do
    n=100
    if [ "$release" = 18.7 ]; then n=157; fi
    for fault in index heap; do
        case "$fault" in
            index) block=1 other=heap action=rebuild wrong=restore clean=4 ;;
            heap) block=0 other=index action=restore wrong=rebuild clean=5 ;;
        esac
        run example 0
        run alternative 0
        run "$wrong" 1
    done
done
