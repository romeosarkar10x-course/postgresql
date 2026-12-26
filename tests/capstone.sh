#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cat > "$scratch/plan" << 'SQL'
-- fix
create index concurrently recent on taps(gate,fare desc,ticket desc);
-- migrate
alter table taps add column channel text not null default 'desk' check(channel in ('desk','app'));
update rollout set mobile=true;
-- recover
grant insert on taps to scanner;
-- rollback
update rollout set mobile=false;
SQL
run() {
    echo "$pin $1 $2"
    status=0
    ./fieldwork/run.sh capstone "$pin" "$1" "$scratch/input" > "$scratch/log" 2>&1 || status=$?
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || {
        tail "$scratch/log"
        exit 1
    }
    if [ "$2" = valid ]; then
        [ "$status" = 0 ] && grep -F "Verified $pin capstone seed $1 after crash recovery." "$scratch/log" || {
            tail -30 "$scratch/log"
            exit 1
        }
        grep -q '"event":"grade".*"lost":0,"duplicates":0.*"grants":true,"constraints":true,"rollback":true' "$scratch/log"
        grep -q '"event":"recovery"' "$scratch/log"
        requests=$(grep -c '^{"event":"request"' "$scratch/log")
        [ "$requests" = "$(grep -c '^{"event":"ack"' "$scratch/log")" ]
        grep '"event":"drained"' "$scratch/log" | grep -Fq "\"requests\":$requests,\"acknowledged\":$requests}"
        grep -q '|app$' "$scratch/log"
        grep -q '|desk$' "$scratch/log"
    else
        [ "$status" != 0 ] && grep -Fq "$2" "$scratch/log" || {
            tail -30 "$scratch/log"
            exit 1
        }
    fi
}
for pin in 17.12 18.7; do
    cp "$scratch/plan" "$scratch/input"
    run 271 valid
    node tests/capstone-grade.cjs "$scratch/log"
    run 899 valid
    sed 's/fare desc,ticket desc/fare,ticket/;s/channel text/channel varchar(4)/' "$scratch/plan" > "$scratch/input"
    run 899 valid
    sed 's/(gate,fare desc,ticket desc)/(ticket)/' "$scratch/plan" > "$scratch/input"
    run 271 'Lookup budget'
    sed 's/ default .desk.//' "$scratch/plan" > "$scratch/input"
    run 271 'contains null values'
    sed 's/grant insert/grant select/' "$scratch/plan" > "$scratch/input"
    run 271 'Recovery budget'
    sed 's/mobile=false/mobile=true/' "$scratch/plan" > "$scratch/input"
    run 271 'legacy routing'
    sed 's/grant insert/grant insert,update/' "$scratch/plan" > "$scratch/input"
    run 271 'Table grants'
    sed 's/ check(channel.*;/;/' "$scratch/plan" > "$scratch/input"
    run 271 'Constraint probe'
    sed '/-- rollback/a delete from taps where ticket=2000001;' "$scratch/plan" > "$scratch/input"
    run 271 'Lost receipts'
    sed "/-- rollback/a update taps set channel='desk' where channel='app';" "$scratch/plan" > "$scratch/input"
    run 271 'Altered ticket'
done
