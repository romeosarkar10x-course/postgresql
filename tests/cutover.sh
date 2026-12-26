#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
log=$(mktemp)
trap 'rm -f "$log"' EXIT
check() {
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    echo "$method $policy exit $status"
    if [ "$status" != "$1" ]; then
        cat "$log"
        exit 1
    fi
}
run() {
    method=$1
    policy=$2
    status=0
    ./fieldwork/run.sh cutover "$method" "$policy" > "$log" 2>&1 || status=$?
    check "$3"
    if [ "$status" = 124 ]; then return; fi
    cat "$log"
    source=170012
    target=180007
    case "$method" in
        physical17) target=$source ;;
        physical18) source=$target ;;
    esac
    grep -Fxq "ready method=$method policy=$policy source=$source" "$log"
    grep -Eq "^candidate=$target boundary=[1-9][0-9]*$" "$log"
    case "$method" in
        physical* | logical) grep -Eq '^lag_rows=([3-9]|[1-9][0-9]+) remaining_rows=0$' "$log" ;;
    esac
    grep -Eq '^rollback missing=([3-9]|[1-9][0-9]+) target=offline$' "$log"
    if [ "$policy" = redirect ]; then
        grep -Fxq 'Unsafe redirect would lose acknowledged sales' "$log"
        return
    fi
    for port in 5433 5432; do
        grep -Eq "^port=$port hstore[|]ICU=[0-9.]+[|][0-9.]+ stats_before=[01] stats_after=1 sequence_floor=[1-9][0-9]+$" "$log"
        grep -Eq "^route=$port paused_ms=[1-9][0-9]* retries=[1-9][0-9]*$" "$log"
    done
    grep -Eq "^Verified $method $policy receipts=[1-9][0-9]+ missing=0 duplicates=0[.]$" "$log"
}
DRILL_TIMEOUT=1 run upgrade replay 124
for move in physical17 physical18 logical offline upgrade; do
    run "$move" replay 0
    run "$move" replace 0
    run "$move" redirect 1
done
