#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-replay.sql << 'SQL'$/,/^SQL$/p" fieldwork/replay.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE FUNCTION claim(text,int) RETURNS text LANGUAGE sql AS $$
    WITH inserted AS (INSERT INTO receipts VALUES ($1,$2) ON CONFLICT DO NOTHING RETURNING id)
    SELECT CASE WHEN EXISTS (SELECT FROM inserted) THEN 'new'
                WHEN (SELECT units FROM receipts WHERE id=$1)=$2 THEN 'repeat'
                ELSE 'conflict' END
$$;
SQL
sed "s/RETURN 'repeat'/RETURN 'new'/" "$scratch/example" > "$scratch/double"
sed "s/RETURN 'conflict'/RETURN 'repeat'/" "$scratch/example" > "$scratch/ignore"
sed 's/RETURN .conflict./UPDATE receipts SET units=$2 WHERE id=$1; &/' "$scratch/example" > "$scratch/overwrite"
sed 's/VALUES ($1,$2)/VALUES ($1,$2+1)/' "$scratch/example" > "$scratch/wrong"
run() {
    status=0
    ./fieldwork/run.sh replay "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    grep -Fxq "receipts $1-lost=$5 remaining $((100 - $5)) revision 0" "$scratch/log"
    grep -Fxq "$1-lost unknown revisions 0 wait ms none" "$scratch/log"
    grep -Fxq "$1-retry 23514 revisions 0 wait ms none" "$scratch/log"
    grep -Fxq "$1-retry 40001 -> 40001 -> 40001 revisions 0,1,2 wait ms 12,35" "$scratch/log"
    grep -Fxq "$1-retry 40001 -> 40001 -> new revisions 3,4,5 wait ms 15,20" "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour replay after crash recovery." 3
    run depot alternative 0 "Verified $release depot replay after crash recovery." 8
    run harbour double 1 'Expected replay.'
    run harbour ignore 1 'Expected payload conflict.'
    run harbour overwrite 1 'Expected immutable receipts.'
    run harbour wrong 1 'Expected immutable receipts.'
done
