#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "$#" -gt 0 ]; then sh fieldwork/build-pgxs.sh "$@"; fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/desk" << 'MODEL'
plain k+1 k+s 0 0
ordered k+1 n+1 k+s n+1
indexed k+1 0 0 0
MODEL
cat > "$work/depot" << 'MODEL'
indexed 1+k 0 0 0
ordered 1+k 1+n s+k 1+n
plain 1+k s+k 0 0
MODEL
sed 's/plain k+1/plain k/' "$work/desk" > "$work/limit"
sed 's/plain k+1 k+s/plain k+1 k/' "$work/desk" > "$work/scan"
sed 's/n+1/k+s/g' "$work/desk" > "$work/sort"
log=$work/log
check_cleanup() {
    scratch=$(awk '/^Private executor / {print $3}' "$log")
    [ -n "$scratch" ] && [ ! -e "$scratch" ]
}
run() {
    status=0
    ./fieldwork/run.sh executor "$pin" "$1" "$work/$2" > "$log" 2>&1 || status=$?
    if ! check_cleanup || [ "$status" != "$3" ] || ! grep -Fq "$4" "$log"; then
        cat "$log"
        exit 1
    fi
    tail -1 "$log"
}
export PGDATA=/missing PGOPTIONS=-cno_such_setting=1
# Hold the prediction stream open so timeout always fires inside the private directory.
mkfifo "$work/pending"
exec 4<> "$work/pending"
for pin in 17.12 18.7; do
    status=0
    DRILL_TIMEOUT=1 ./fieldwork/run.sh executor "$pin" desk "$work/pending" > "$log" 2>&1 || status=$?
    [ "$status" = 124 ]
    check_cleanup
    : > "$log"
    ./fieldwork/run.sh executor "$pin" depot "$work/depot" > "$log" 2>&1 &
    runner=$!
    while ! grep -q '^CREATE TABLE receipts' "$log"; do
        kill -0 "$runner" || {
            cat "$log"
            exit 1
        }
        sleep 0.01
    done
    kill -TERM "$runner"
    status=0
    wait "$runner" || status=$?
    [ "$status" = 130 ]
    check_cleanup
    run desk desk 0 "Verified $pin desk executor."
    run desk limit 1 'plain prediction failed'
    # Ignoring OFFSET passes the first desk query alone.
    run desk scan 1 'plain prediction failed'
    grep -q 'OFFSET 2;' "$log"
    run desk sort 1 'ordered prediction failed'
    run depot depot 0 "Verified $pin depot executor."
    run desk desk 0 "Verified $pin desk executor."
done
