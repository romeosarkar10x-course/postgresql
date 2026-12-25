#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-reference.sql << 'SQL'$/,/^SQL$/p" fieldwork/reference.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
SELECT DISTINCT ON (dock) dock, id, units
FROM docks LEFT JOIN loads USING (dock)
ORDER BY dock, units DESC, id;
SQL
sed 's/id ASC/id DESC/' "$scratch/example" > "$scratch/tie"
sed 's/LEFT JOIN/INNER JOIN/' "$scratch/example" > "$scratch/inner"
sed "s/winner.id/coalesce(winner.id::text,'')/" "$scratch/example" > "$scratch/empty"
sed 's/ORDER BY d.dock;/ORDER BY d.dock DESC;/' "$scratch/example" > "$scratch/order"
printf '%s\n' 'DELETE FROM loads WHERE dock IS NULL;' > "$scratch/write"
cat "$scratch/example" >> "$scratch/write"

run() {
    status=0
    ./fieldwork/run.sh reference "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    [ -n "$name" ] && [ -z "$remaining" ] || exit 1
    if [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    if [ "$status" = 0 ]; then
        for fixture in fieldwork/reference/*.case; do
            grep -Fxq "Checked $(basename "$fixture" .case)" "$scratch/log"
        done
        for message in 'close twice rejected 34000' 'invalid label id rejected 22P02' \
            'ordinary cursor outside transaction rejected 25P01' 'backward fetch rejected 55000' \
            'move after commit rejected 34000' 'held,t' 'outbound' '4,"say ""hi"""' 'labels after failed import'; do
            grep -Fxq "$message" "$scratch/log"
        done
        for message in 'abort chain without transaction rejected 25P01' 'late begin isolation rejected 25001' \
            'deferred duplicate at commit rejected 23505' 'commit prepared twice rejected 42704' \
            'end chain without transaction rejected 25P01' 'busy gate rejected 55P03' \
            'duplicate prepared id rejected 42710' 'release lost child rejected 3B001' \
            'rollback chain without transaction rejected 25P01' 'rollback prepared twice rejected 42704' \
            'undo absent checkpoint rejected 3B001' 'savepoint without transaction rejected 25P01' \
            'pending duplicate ticket rejected 23505' 'late isolation change rejected 25001' \
            'late start write rejected 25001' 'stage,0' 'no prepared transactions remain' \
            'gate after unlock' 'reuse checkpoint' 'rollback keeps isolation with chain'; do
            grep -Fxq "$message" "$scratch/log"
        done
        grep -Fxq 'duplicate arrival rejected 23505' "$scratch/log"
        grep -Fxq 'repeated upsert rejected 21000' "$scratch/log"
        grep -Fxq 'overdrawn reserve rejected 23514' "$scratch/log"
        grep -Fxq 'held dispatch rejected 23503' "$scratch/log"
        grep -Fxq 'repeated stock match rejected 21000' "$scratch/log"
        case "$1" in
            harbour)
                grep -Fxq '1,"pier, west"' "$scratch/log"
                shipment=5
                update='1,9,7'
                deleted='DELETE,2,4'
                sent='dispatched,1'
                total='1,8'
                ;;
            depot)
                grep -Fxq '1,"bay, east"' "$scratch/log"
                shipment=8
                update='1,9,3'
                deleted='DELETE,1,5'
                sent='dispatched,2'
                total='1,12'
                ;;
        esac
        for message in 'duplicate quote rejected 42P05' 'missing units rejected 42601' \
            'remove quote twice rejected 26000' 'timing without analysis rejected 22023' \
            'negative lock timeout rejected 22023' 'show unknown setting rejected 42704' \
            'reset unknown setting rejected 42704' 'discard inside transaction rejected 25001' \
            'listen wildcard rejected 42601' 'oversized notification rejected 22023' \
            'cancel two channels at once rejected 42601' 'quote_load,{integer},t' 'stored loads' \
            'large' 'Insert,NULL' 'Insert,1' 'stored weight' "${shipment}ms" "${shipment}MB" \
            "1,${shipment}s" '0,3s' 'committed subscriptions' 'cancel subscriptions' \
            "Asynchronous notification \"$1\" with payload \"$shipment units\" received"; do
            grep -Fxq "$message" "$scratch/log"
        done
        for row in "accepted,$shipment" "$update" "$deleted" "$sent" "$total" 'INSERT,3,6'; do
            grep -Fxq "$row" "$scratch/log"
        done
        grep -Fxq 'multiple scalar rows rejected 21000' "$scratch/log"
        grep -Fxq 'missing lateral rejected 42P01' "$scratch/log"
        grep -Fxq '3,2,t,4' "$scratch/log"
        grep -Fxq 'unequal widths rejected 42601' "$scratch/log"
        grep -Fxq 'incompatible column rejected 42804' "$scratch/log"
        grep -Fxq "Verified $release $1 reference." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 '10,1,5'
    run harbour tie 1 '10,2,5'
    run depot tie 1 '30,5,4'
    run depot inner 1 'submitted report expected'
    run depot empty 1 '20,,NULL'
    run depot order 1 'submitted report expected'
    run depot write 3 'read-only transaction'
    run depot alternative 0 '30,3,4'
    run depot example 0 '10,2,8'
done
