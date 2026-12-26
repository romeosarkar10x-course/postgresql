#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-port.sql << 'SQL'$/,/^SQL$/p" fieldwork/portability.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
SELECT s.dock, s.id, coalesce(sum(c.cents),0)
FROM shipment s LEFT JOIN charge c ON c.shipment_id=s.id
WHERE s.shipped <= '2026-01-02' AND NOT EXISTS (
    SELECT 1 FROM shipment other
    WHERE other.dock=s.dock AND other.shipped <= '2026-01-02'
    AND (other.shipped,other.id) > (s.shipped,s.id)
)
GROUP BY s.dock, s.id ORDER BY s.dock;
SQL
sed 's/id DESC/id ASC/' "$scratch/example" > "$scratch/tie"
sed 's/LEFT JOIN/JOIN/' "$scratch/example" > "$scratch/inner"
sed 's/shipped DESC, id DESC/id DESC/' "$scratch/example" > "$scratch/id"
sed 's/sum(cents)/sum(DISTINCT cents)/' "$scratch/example" > "$scratch/sum"
echo "VALUES ('A',2,55), ('B',3,0)" > "$scratch/constant"
echo "ATTACH DATABASE '$scratch/escape' AS other" > "$scratch/attach"
run() {
    status=0
    ./fieldwork/run.sh portability "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    if [ -z "$name" ] || [ -n "$(docker ps -aq --filter "name=^/$name$")" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        for line in "PostgreSQL $release" 'PostgreSQL keyword 42601' 'PostgreSQL limit 42701' 'PostgreSQL syntax 1' \
            'PostgreSQL behavior 2026-01-02' 'SQLite keyword accepted' 'SQLite limit accepted' 'SQLite behavior NULL'; do
            grep -Fxq "$line" "$scratch/log"
        done
        grep -Eq '^SQLite syntax .*syntax error' "$scratch/log"
        rows="[('A', 2, 55), ('B', 3, 0)]"
        if [ "$1" = depot ]; then rows="[('A', 2, 55), ('B', 6, -5), ('D', 7, 14)]"; fi
        changed="[('A', 9, 12), ('B', 3, 0), ('C', 10, 0)]"
        if [ "$1" = depot ]; then changed="[('A', 9, 12), ('B', 6, -5), ('C', 10, 0), ('D', 7, 14)]"; fi
        for engine in PostgreSQL SQLite; do
            grep -Fxq "$engine rows $rows" "$scratch/log"
            grep -Fxq "$engine rows $changed" "$scratch/log"
        done
    fi
}
for release in 17.12 18.7; do
    for site in harbour depot; do
        for answer in example alternative; do
            run "$site" "$answer" 0 "Verified $release $site portability."
        done
    done
    run harbour tie 1 'Report mismatch on initial'
    run harbour inner 1 'Report mismatch on initial'
    run depot id 1 'Report mismatch on initial'
    run depot sum 1 'Report mismatch on initial'
    run harbour constant 1 'Report mismatch on retest'
    run harbour attach 1 'Rejected SQLite query: not authorized'
    [ ! -e "$scratch/escape" ]
done
