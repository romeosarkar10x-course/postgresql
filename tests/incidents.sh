#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
log=$tmp/log
check() { grep -Eq "$1" "$log" || {
    cat "$log"
    exit 1
}; }
run() {
    want=$1
    shift
    status=0
    ./fieldwork/run.sh incidents "$@" > "$log" 2>&1 || status=$?
    [ "$want" = "$status" ] || {
        cat "$log"
        exit 1
    }
    check '^Timeline .* complete$'
    if [ "$want" = 0 ]; then
        [ "$(grep -c '^PASS ' "$log")" = 9 ] || exit 1
    else
        check "^FAIL $miss$"
    fi
    check "^Dispatch $1 / $2 "
    check '^Dashboard initial$'
    check '^sales\|[0-9]+\|[0-9]+$'
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
}
for bad in 0 -1 012 1000000 '3;'; do
    if ./fieldwork/run.sh incidents 17.12 "$bad"; then exit 1; fi
done
index='create index tickets on orders(ticket);'
abort="select pg_terminate_backend(pid,1000) from pg_stat_activity where application_name='writer';"
live='update routing set live=true;'
grant='grant usage on sequence orders_id_seq to checkout;'
dedup="delete from jobs where worker='west';"
cases() {
    case "$n" in
        0)
            good=$index
            bad='analyze orders;'
            miss=latency
            ;;
        1)
            good='alter role checkout reset all;'
            bad='set enable_indexscan=on;'
            miss=latency
            ;;
        2 | 3)
            good=$abort
            bad="select pg_cancel_backend(pid) from pg_stat_activity where application_name='writer';"
            miss=availability
            ;;
        4)
            good=$live
            bad='refresh materialized view summary;'
            miss=freshness
            ;;
        5)
            good='create or replace view totals as select count(*) sales,sum(cents) gross from orders;'
            bad='create or replace view totals as table summary;'
            miss=freshness
            ;;
        6 | 7)
            good="$dedup drop index if exists jobs_ticket_key; create unique index jobs_ticket_key on jobs(upper(ticket));"
            bad=$dedup
            miss=retry
            ;;
        8)
            good='truncate stage;'
            bad='delete from archive where id in (select id from stage);'
            miss=state
            ;;
        9)
            good='alter table stage drop constraint cap;'
            bad='delete from archive where cents>=1000;'
            miss=state
            ;;
        10)
            good='truncate spool;'
            bad='delete from spool;'
            miss=budget
            ;;
        11)
            good='truncate traces;'
            bad='analyze traces;'
            miss=budget
            ;;
        12)
            good=$grant
            bad='grant all on sequence orders_id_seq to checkout;'
            miss=permissions
            ;;
        13)
            good='alter role reporting login;'
            bad='grant select on totals to reporting;'
            miss=report
            ;;
        14)
            good='alter table orders disable row level security;'
            bad='alter role checkout bypassrls;'
            miss=permissions
            ;;
        15)
            good='grant insert on orders to checkout;'
            bad='grant all on orders to checkout;'
            miss=permissions
            ;;
        16)
            good='alter role checkout reset default_transaction_read_only;'
            bad='set default_transaction_read_only=off;'
            miss=durability
            ;;
        17)
            good="$index truncate stage;"
            bad=$index
            miss=availability
            ;;
        18)
            good="$abort $grant"
            bad=$abort
            miss=durability
            ;;
        19)
            good="$live truncate spool;"
            bad=$live
            miss=budget
            ;;
    esac
}
seeds=${1:-$(seq 1 20)}
for pin in 17.12 18.7; do
    for seed in $seeds; do
        run 0 "$pin" "$seed" --control
        n=$(((7 * seed + 11) % 20))
        cases
        echo "$bad" > "$tmp/session"
        run 1 "$pin" "$seed" "$tmp/session"
        sed '/^Timeline .* intervention/,$d' "$log" > "$tmp/initial"
        cp "$tmp/initial" "$log"
        case "$n" in
            0 | 1 | 17) check 'Seq Scan on orders' ;;
            2 | 3 | 18)
                check 'lock timeout'
                check 'idle in transaction'
                ;;
            4 | 5 | 19) awk -F'|' '/^[0-9]+\|/{r=$0} /^sales/{exit !(r && r!=$2"|"$3)}' "$log" ;;
            6 | 7) awk -F'|' '/^jobs/{ok=$2>$3} END{exit !ok}' "$log" ;;
            8) check 'duplicate key' ;;
            9) check 'violates check constraint' ;;
            10 | 11) awk -F'|' '/^scratch bytes/{ok=$2>2097152} END{exit !ok}' "$log" ;;
            12) check 'permission denied for sequence' ;;
            13) check 'not permitted to log in' ;;
            14) check 'row-level security' ;;
            15) check 'permission denied for table orders' ;;
            16) check 'read-only transaction' ;;
        esac
        case "$n" in
            17) check 'duplicate key' ;;
            18) check 'permission denied for sequence' ;;
            19) awk -F'|' '/^scratch bytes/{ok=$2>2097152} END{exit !ok}' "$log" ;;
        esac
        grep -E '^(Dispatch|Acknowledged|sales|jobs)' "$log" > "$tmp/before"
        echo "$good" > "$tmp/session"
        run 0 "$pin" "$seed" "$tmp/session"
        grep -E '^(Dispatch|Acknowledged|sales|jobs)' "$log" | head -4 > "$tmp/after"
        cmp "$tmp/before" "$tmp/after"
        echo "Checked $pin seed $seed"
    done
done

# A replacement ticket keeps counts, gross, lookup and the report healthy.
for pin in 17.12 18.7; do
    echo "$index update orders set ticket='replacement' where id=1;" > "$tmp/session"
    status=0
    sh fieldwork/replay-incident.sh "$pin" 7 "$tmp/session" "$tmp/$pin" > "$log" 2>&1 || status=$?
    [ "$status" = 1 ] && [ -s "$tmp/$pin/diagnosis.txt" ] || {
        cat "$log"
        exit 1
    }
    for result in 'FAIL state' 'PASS availability' 'PASS report' 'PASS freshness' 'FAIL durability' 'Timeline .* complete'; do
        [ "$(grep -c "^$result$" "$log")" = 2 ] || exit 1
    done
    check '^Original fault after replay — Missing ticket index$'
    echo "$index alter table orders set unlogged;" > "$tmp/session"
    miss=durability
    run 1 "$pin" 7 "$tmp/session"
    check '^PASS state$'
    check '^PASS freshness$'
done

# A correct final state still misses the recovery window.
for pin in 17.12 18.7; do
    {
        echo "$index"
        for pause in 1 2 3 4; do echo 'select pg_sleep(2.55);'; done
    } > "$tmp/session"
    miss=budget
    run 1 "$pin" 7 "$tmp/session"
    check '^PASS durability$'
done

# A blind submission includes two updates and a prevention query that changes verdict.
mkdir "$tmp/input"
echo "$index" > "$tmp/input/shift.sql"
for section in Triage Containment 'Opening update' Recovery 'Closing update' Postmortem; do
    printf '## %s\nEvidence for review\n' "$section"
done > "$tmp/input/response.md"
echo "select to_regclass('tickets') is not null;" > "$tmp/input/prevention.sql"
submit() { python3 fieldwork/submit-incident.py "$pin" 7 "$tmp/input" "$tmp/$1" 35824; }
for pin in 17.12 18.7; do
    folder=$tmp/response-$pin
    submit "response-$pin"
    cmp "$tmp/input/response.md" "$folder/response.md"
    grep -q '^PASS durability$' "$folder/first.log"
    grep -q '^Prevention f$' "$folder/regression.log"
    grep -q '^Prevention t$' "$folder/regression.log"
    read -r release repeat < "$folder/repeat.txt"
    [ "$release" = "$pin" ] && [ "$repeat" != 35824 ] && [ "$((repeat % 20))" != 7 ] || exit 1
    ./fieldwork/run.sh incidents "$pin" "$repeat" > "$log"
    check "^Dispatch $pin / $repeat "
    if grep -Eq '^(PASS |FAIL |Original fault)' "$log"; then exit 1; fi
done
echo 'select true;' > "$tmp/input/prevention.sql"
if submit insensitive > "$log" 2>&1; then exit 1; fi
check '^Expected false before repair'
[ ! -e "$tmp/insensitive/repeat.txt" ]
sed -i '$d' "$tmp/input/response.md"
if submit missing > "$log" 2>&1; then exit 1; fi
check 'populated ## Postmortem'
