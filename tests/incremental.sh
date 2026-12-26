#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-incremental.sql << 'SQL'$/,/^SQL$/p" fieldwork/incremental.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE VIEW protected AS
WITH RECURSIVE reach(name) AS (
    TABLE targets UNION ALL
    SELECT e.dependency FROM reach r, edges e WHERE r.name=e.child
)
SELECT name FROM reach;
SQL
sed "s/SELECT name FROM needed;/SELECT name FROM needed WHERE name NOT LIKE '%pg_wal%';/" "$scratch/example" > "$scratch/wal"
sed "s/SELECT name FROM needed;/SELECT name FROM needed WHERE name NOT LIKE '%INCREMENTAL%';/" "$scratch/example" > "$scratch/file"
echo 'CREATE VIEW protected AS SELECT name FROM targets;' > "$scratch/leaf"
echo 'CREATE VIEW protected AS SELECT name FROM targets UNION SELECT dependency FROM edges JOIN targets ON child=name;' > "$scratch/direct"
echo 'CREATE VIEW protected AS SELECT name FROM targets UNION SELECT dependency FROM edges;' > "$scratch/all"
sed "s/SELECT name FROM targets/SELECT 'tip'::text/" "$scratch/example" > "$scratch/fixed"
run() {
    status=0
    ./fieldwork/run.sh incremental "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" != 0 ]; then
        if grep -q '^Expired' "$scratch/log"; then exit 1; fi
        return 0
    fi
    grep -q '^summary|' "$scratch/log"
    [ "$(grep -c '^backup successfully verified' "$scratch/log")" = 7 ]
    awk '/^ALERT blocked expiry/ {n++} /^Expired/ {if(n!=5) exit 1} END {if(n!=5) exit 1}' "$scratch/log"
    grep -Eq '^ALERT blocked expiry of tip/pg_wal/[0-9A-F]{24} while present$' "$scratch/log"
    grep -Fxq "Expired old_$1" "$scratch/log"
    grep -Fxq "fault=none last=tip receipts=$5,$(($5 + 1)),$(($5 + 2))" "$scratch/log"
    grep -Fxq "fault=parent last=full receipts=$5" "$scratch/log"
    for fault in file wal; do
        grep -Fxq "fault=$fault last=middle receipts=$5,$(($5 + 1))" "$scratch/log"
    done
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour incremental." 10
    run depot alternative 0 "Verified $release depot incremental." 70
    run harbour leaf 1 'Unprotected dependency middle'
    run depot direct 1 'Unprotected dependency full'
    run harbour wal 1 'Unprotected dependency tip/pg_wal/'
    run depot file 1 'Unprotected dependency tip/base/'
    run depot fixed 1 'Expected only full and middle after changing targets.'
    run harbour all 1 'Obsolete copy blocked.'
done
