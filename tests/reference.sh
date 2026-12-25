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
        for message in 'invalid index fill rejected 22023' 'unknown snapshot column rejected 42703' \
            'occupied namespace rejected 42P06' 'restart below minimum rejected 22023' \
            'invalid weight limit rejected 23514' 'occupied view column rejected 42701' \
            'unknown label column rejected 42703' 'duplicate batch keys rejected 23505' \
            'duplicate snapshot rejected 42P07' 'duplicate intake rejected 42P06' 'zero step rejected 22023' \
            'duplicate pallet column rejected 42701' 'repeat copy rejected 42P07' \
            'change view type rejected 42P16' 'primary key index rejected 2BP01' \
            'dependent closing report rejected 2BP01' 'nonempty namespace rejected 2BP01' \
            'receipt default dependency rejected 2BP01' 'bins in use rejected 2BP01' \
            'dependent scans rejected 2BP01' 'concurrent first refresh rejected 0A000' \
            'repeat staging rejected 42P07' 'referenced lots rejected 0A000' "intake,parcels,$shipment" \
            "NULL,checked.crates,$shipment" "$shipment,99,0,0" "r,u,$shipment" "$shipment per box" \
            "integer,$((shipment + 1))" "m,t,$shipment,99" "t,t,active,NULL,$shipment" \
            "cargo_number,cargo_number,$shipment" "NULL,racks_pkey,$shipment" 'reused lot number' \
            'after refresh' 'waybill numbers' 'parcel numbers'; do
            grep -Fxq "$message" "$scratch/log"
        done
        for message in 'missing aggregate signature rejected 42883' 'validate old count rejected 23514' \
            'new large count rejected 23514' 'wrong tally signature rejected 42883' \
            'occupied procedure name rejected 42723' 'wrong routine signature rejected 42883' \
            'repeat packed label rejected 42710' 'missing output argument rejected 42883' \
            'bad accumulator rejected 42883' 'duplicate bundle cast rejected 42710' \
            'duplicate box domain rejected 42710' 'empty carton rejected 23514' \
            'replace result type rejected 42P13' 'duplicate receiver rejected 42723' \
            'duplicate cargo attribute rejected 42701' 'cancel count rejected P0001' \
            'minimum dependency rejected 2BP01' 'remove crate cast twice rejected 42704' \
            'missing crate cast rejected 42846' 'mass column dependency rejected 2BP01' \
            'charge dependency rejected 2BP01' 'remove sender twice rejected 42883' \
            'ambiguous tag rejected 42725' 'lane dependency rejected 2BP01' "box_count,$shipment" \
            "small,f,$shipment" "cargo,$shipment,t" "packed,$shipment" "a,f,$shipment" "f,i,$((shipment * 2))" \
            "t,NULL,$shipment" "p,$shipment" "NULL,f,$shipment" "$shipment KG" \
            "$((shipment / 2)),$((shipment % 2))" "$shipment,$shipment,$((shipment * (shipment + 1) / 2))" \
            "$((shipment + 2)),0,0" "NULL,$shipment,a" 'remaining route' 'remaining scale' \
            'surviving conversion function' 'removed charge' 'renamed packer' 'prior dispatch' \
            'removed minimum'; do
            grep -Fxq "$message" "$scratch/log"
        done
        for message in 'unknown defaults schema rejected 3F000' 'prior forecast read rejected 42501' \
            'enable removed observer rejected 42704' 'missing loader rejected 42704' \
            'check read policy rejected 42601' 'invalid shift limit rejected 22023' \
            'rename old diversion rejected 42704' 'rename old stamp rejected 42704' \
            'restore old agent rejected 42704' 'unknown event rejected 42601' \
            'duplicate crane team rejected 42710' 'duplicate dock policy rejected 42710' \
            'foreign dock write rejected 42501' 'duplicate clerk rejected 42710' \
            'duplicate mirror rejected 42710' 'duplicate spare rejected 42710' \
            'duplicate agent rejected 42710' 'dependent pad report rejected 2BP01' \
            'remove observer twice rejected 42704' 'remove pilots twice rejected 42704' \
            'remove bay access twice rejected 42704' 'lead owns log rejected 2BP01' \
            'remove safeguard twice rejected 42704' 'remove skip twice rejected 42704' \
            'remove agent twice rejected 42704' 'unknown tally column rejected 42703' \
            'read restricted cost rejected 42501' 'missing successor rejected 42704' \
            'dependent voucher grant rejected 2BP01' 'lost voucher read rejected 42501' \
            'unassigned team rejected 42501' 'missing desk agent rejected 22023' 'sorted_stamp' \
            "$shipment,skip_load()" 'filtered build log' 'CREATE TABLE' 'CREATE VIEW' '1,unobserved' \
            "$shipment,$shipment" "redirect,0,$shipment" 'deletion restored' "manifest_reader,10,$shipment" \
            "20,$shipment" 'bay_reader,t,0' 'load_clerk,f,t' "shift_lead,t,$shipment" 'NULL,lead_log,postgres' \
            'parcel_agent,t,f' 'absent_agent,f' 'NULL,dispatch_team' 'crane_team,f,t' 'day_loader,f' \
            'night_loader,t' 'NULL,pilot' "forecast_reader,$shipment" "tally_reader,$shipment" \
            "issuer,$shipment,f" 'NULL,NULL,f,departing' "incoming,$shipment" 'acting_clerk,duty_team' \
            'desk_agent,desk_agent' 'spare per row'; do
            grep -Fxq "$message" "$scratch/log"
        done
        for message in 'unknown wrapper handler rejected 42883' 'missing rail column rejected 42703' \
            'repeat route membership rejected 42710' 'duplicate fetch size rejected 42710' \
            'rename missing subscription rejected 42704' 'duplicate mapped user rejected 42710' \
            'duplicate cargo wrapper rejected 42710' 'duplicate wagon link rejected 42P07' \
            'duplicate load publication rejected 42710' 'duplicate ferry server rejected 42710' \
            'duplicate arrivals subscription rejected 42710' 'duplicate inbound mapping rejected 42710' \
            'stock server dependency rejected 2BP01' 'berth report dependency rejected 2BP01' \
            'remove fare publication twice rejected 42704' 'launch link dependency rejected 2BP01' \
            'remove returns subscription twice rejected 42704' 'remove crane mapping twice rejected 42704' \
            'unmapped crane read rejected 42704' 'repeat customs import rejected 42P07' \
            "postgres_fdw_handler,$shipment" "rail_link,$shipment" "new_routes,$shipment" \
            "fetch_size,$shipment,$shipment" "departures,f,NULL,{${1}_departures}" "{user=postgres},$shipment" \
            "cargo_fdw,$shipment" "wagon_source,$((shipment + 1))" "published_loads,t,f,f,f,$shipment" \
            "ferry,$shipment" "arrivals,f,NULL,{${1}_arrivals}" "inbound_feed,postgres,$shipment" \
            "0,NULL,$shipment" "NULL,NULL,berth_feed_source,$shipment" "0,retained_fares,$shipment" \
            "NULL,launch_source,$shipment" "0,local_returns,$shipment" "crane_feed_link,$shipment" \
            "imported.customs_source,NULL,$((shipment + 1))"; do
            grep -Fxq "$message" "$scratch/log"
        done
        for message in 'duplicate label order rejected 42710' 'rename old dock order rejected 42704' \
            'bin code dependency rejected 2BP01' 'second label default rejected 42710' \
            'rename old dock conversion rejected 42704' 'remove bin conversion twice rejected 42704' \
            'duplicate label search rejected 23505' 'duplicate word mapping rejected 23505' \
            'bin words dependency rejected 2BP01' 'duplicate label words rejected 23505' \
            'unknown dictionary option rejected 22023' 'bin mapping dependency rejected 2BP01' \
            'duplicate label parser rejected 23505' 'rename old dock parser rejected 42704' \
            'parsed bins dependency rejected 2BP01' 'duplicate label template rejected 23505' \
            'rename old dock template rejected 42704' 'parsed terms dependency rejected 2BP01' \
            "$shipment/Z/a" "scan_order,Dock$shipment" "NULL,$shipment" 'label_utf,t,c3a9' \
            'dock_import,LATIN1,UTF8' '0,e9' 'copied mappings' 't,f' "'$shipment':2 'box':1" \
            "NULL,NULL,'boxes':1" '{},{boxes}' '{},NULL' 'dictionary cascade' 'asciiword,Boxes' \
            "uint,$shipment" "scan_parser,Dock$shipment" 'removed bin parser' "{label$shipment}" \
            "scan_template,{dock$shipment}" 'removed bin template'; do
            grep -Fxq "$message" "$scratch/log"
        done
        for message in 'duplicate lane statistics rejected 42710' 'unknown statistics target rejected 42704' \
            'remove bay statistics twice rejected 42704' 'duplicate intake database rejected 42P04' \
            'rename missing database rejected 3D000' 'drop connected database rejected 55006' \
            'duplicate cargo space rejected 42710' 'unknown parcel option rejected 22023' \
            'occupied archive space rejected 55000' 'persistent change in transaction rejected 25001' \
            'unknown image owner rejected 42704' 'unknown sample column rejected 42703' \
            'unprivileged checkpoint rejected 42501' 'unspecified initial order rejected 42704' \
            'reindex heap as index rejected 42809' 'vacuum in transaction rejected 25001' \
            '{d},NULL' 'distinct lane pairs' "route_pairs,$shipment" 'remaining bay' "intake_db,$shipment" \
            "routing_db,${shipment}MB" 'retired database gone' "cargo_space,t,$shipment" \
            "parcel_space,{random_page_cost=$shipment}" 'relocated archive' "${shipment}s,t" \
            'removed persistent timeout' "image_keeper,box$shipment" "units,{$shipment}" 'checkpoint advanced' \
            "t,\"{1,$shipment}\"" 'replacement index' 'swept load estimate'; do
            grep -Fxq "$message" "$scratch/log"
        done
        for message in 'duplicate hstore rejected 42710' 'missing label schema rejected 3F000' \
            'route type dependency rejected 2BP01' 'duplicate dock language rejected 42710' \
            'rename old cargo language rejected 42704' 'yard function dependency rejected 2BP01' \
            'duplicate sum operator rejected 42723' 'missing weight signature rejected 42883' \
            'net units dependency rejected 2BP01' 'duplicate cargo method rejected 42710' \
            'yard storage dependency rejected 2BP01' 'missing module rejected 58P01' \
            'wrong transform argument rejected 42P17' 'remove pallet transform twice rejected 42704' \
            'duplicate load class rejected 42710' 'rename old route class rejected 42704' \
            'bay index dependency rejected 2BP01' 'duplicate dock family rejected 42710' \
            'repeat crate strategy rejected 42710' 'ramp index dependency rejected 2BP01' \
            "hstore,$shipment" 'labels,t' 'remaining path columns' "dock_code,$((shipment * 2))" \
            "arrival_code,$((shipment + 1))" 'removed yard function' "int4pl,$((shipment + 3))" \
            "weights,$((shipment * 3))" "NULL,NULL,$((shipment - 1))" "cargo_heap,$shipment" \
            "heap,$shipment,0" "auto_explain.log_min_duration,$shipment,ms" 'fresh session without module' \
            'integer,parcel_code,int4recv' 'pallet_code,NULL' "load_hash,t,$shipment" 'lane_hash,route_hash' \
            "NULL,$shipment,0" 'dock_family,hash,0' 'crate_family,1,int4eq,hashint4' 'removed ramp family'; do
            grep -Fxq "$message" "$scratch/log"
        done
        for message in 'dummy,classified' 'unknown manifest label rejected 42602' 'label after rejection' \
            'clear manifest label' "0,$shipment"; do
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
