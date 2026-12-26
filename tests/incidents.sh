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
    ./fieldwork/run.sh incidents "$@" > "$log" 2>&1 || {
        cat "$log"
        exit 1
    }
    check "^Dispatch $1 / $2 "
    check '^Dashboard initial$'
    check '^sales\|[0-9]+\|[0-9]+$'
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
}
for bad in 0 -1 012 1000000 '3;'; do
    if ./fieldwork/run.sh incidents 17.12 "$bad"; then exit 1; fi
done
echo 'select 42 as diagnostic;' > "$tmp/session"
for pin in 17.12 18.7; do
    for seed in $(seq 1 20); do
        run "$pin" "$seed"
        n=$(((7 * seed + 11) % 20))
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
        echo "Checked $pin seed $seed"
    done
    grep -E '^(Dispatch|Acknowledged|sales|jobs)' "$log" > "$tmp/before"
    run "$pin" 20 "$tmp/session"
    check diagnostic
    check '^Dashboard current$'
    grep -E '^(Dispatch|Acknowledged|sales|jobs)' "$log" | head -4 > "$tmp/after"
    cmp "$tmp/before" "$tmp/after"
done
