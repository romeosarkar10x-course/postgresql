#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-diagnose.sql << 'SQL'$/,/^SQL$/p" fieldwork/diagnose.md | sed '1d;$d' > "$scratch/example"
echo 'CREATE VIEW repaired AS SELECT id, units+0 AS units FROM tickets;' > "$scratch/alternative"
echo 'CREATE VIEW repaired AS TABLE regressed;' > "$scratch/slow"
echo 'CREATE VIEW repaired AS SELECT * FROM tickets WHERE units IS NOT NULL;' > "$scratch/missing"
echo 'CREATE VIEW repaired AS TABLE tickets UNION ALL SELECT * FROM tickets WHERE id<0;' > "$scratch/duplicate"
echo 'SELECT pg_sleep(120);' > "$scratch/timeout"
run() {
    status=0
    ./fieldwork/run.sh diagnose "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ "$3" = 124 ]; then expected="Fieldwork container $name"; else expected=$4; fi
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$expected" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    for directory in ".diagnose.$name."*; do [ ! -e "$directory" ] || exit 1; done
    [ "$status" = 0 ] || return 0
    grep -Eq '^cpu pid=.*[|]none[|]none[|]\{\}$' "$scratch/log"
    grep -Eq '^disk pid=.*[|]IO[|]DataFileRead[|]\{\}$' "$scratch/log"
    grep -Eq '^lock pid=.*[|]Lock[|]transactionid[|]\{[0-9]+\}$' "$scratch/log"
    grep -Fxq 'lock Linux state S' "$scratch/log"
    grep -Eq '^cpu ticks=[1-9][0-9]* read_bytes=0 result=25600000$' "$scratch/log"
    grep -Eq 'Tid Scan on pages .*rows=1(\.00)? loops=6144' "$scratch/log"
    grep -Fq 'WAL: records=' "$scratch/log"
    if grep -q 'Buffers: temp' "$scratch/log"; then exit 1; fi
    awk -F'|' '
        /^replay / {if ($2!=50 || $3!=40 || $5!=0 || $6<=0) exit 1; hits[$1]=$4}
        /^disk ticks=/ {split($0,a,"[= ]"); if (a[5]<50331648) exit 1; disk++}
        /^disk pg_stat_io/ {split($2,a," "); if (a[2]<6144 || $3<=0) exit 1; io++}
        /^disk calls/ {if ($9<6144 || $10<=0) exit 1; reads++}
        /^lock calls/ {if ($11<=0) exit 1; wal++}
        /Query Text: / {plans++}
        /"Node Type":/ {nodes[++n]=$0}
        /"Plan Rows":/ {estimates++}
        /"Actual Loops":/ {loops++}
        /"WAL Bytes":/ {bytes++}
        END {if (hits["replay original"]<=0 || hits["replay repaired"]<=0 ||
                 hits["replay regressed"]<10*hits["replay repaired"] ||
                 !disk || !io || !reads || !wal || plans!=3 || estimates<3 || loops<3 || bytes<3 ||
                 nodes[1]!~/Index Scan/ || nodes[2]!~/Seq Scan/ || nodes[3]!~/Index Scan/) exit 1}' "$scratch/log" || {
        cat "$scratch/log"
        exit 1
    }
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour diagnose."
    run depot alternative 0 "Verified $release depot diagnose."
    run harbour slow 1 'Expected at least 90% fewer shared hits.'
    DRILL_TIMEOUT=3 run harbour timeout 124
    for error in missing duplicate; do
        run depot "$error" 1 'Expected every current ticket and quantity exactly once.'
    done
done
