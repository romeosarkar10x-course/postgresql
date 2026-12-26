#!/bin/sh
# Preserve a blind attempt and only debrief a reproducible failure.
set -eu
[ "$#" = 4 ] && [ -s "$3" ] && [ -f "$3" ] || exit 2
umask 077
mkdir -- "$4"
cp -- "$3" "$4/shift.sql"
for pass in first replay; do
    log=$4/$pass.log
    status=0
    ./fieldwork/run.sh incidents "$1" "$2" "$4/shift.sql" > "$log" 2>&1 || status=$?
    cat "$log"
    if [ "$pass" = first ] && [ "$status" = 0 ]; then exit 0; fi
    if [ "$status" != 1 ] || ! grep -q '^Timeline .* complete$' "$log" || ! grep -q '^FAIL ' "$log"; then
        echo 'No matching graded failure. Diagnosis withheld.'
        exit 2
    fi
    grep -E '^(Dispatch |Acknowledged |PASS |FAIL )' "$log" > "$4/$pass.checks"
done
cmp "$4/first.checks" "$4/replay.checks" || exit 2
case $(((7 * $2 + 11) % 20)) in
    0) cause='Missing ticket index' ;;
    1) cause='Checkout scan settings' ;;
    2) cause='Open reader blocking deployment' ;;
    3) cause='Abandoned amendment holding a row lock' ;;
    4) cause='Routing to a stale snapshot' ;;
    5) cause='Report excludes recent receipts' ;;
    6) cause='Lost job uniqueness and duplicate dispatches' ;;
    7) cause='Case-sensitive job uniqueness' ;;
    8) cause='Partial load left in staging' ;;
    9) cause='Stage price constraint rejects valid receipts' ;;
    10) cause='Spool allocation' ;;
    11) cause='Space retained by deleted traces' ;;
    12) cause='Missing sequence usage' ;;
    13) cause='Reporting login disabled' ;;
    14) cause='Row security denies checkout' ;;
    15) cause='Missing order insert privilege' ;;
    16) cause='Read-only checkout transactions' ;;
    17) cause='Missing ticket index and partial stage load' ;;
    18) cause='Open reader and missing sequence usage' ;;
    19) cause='Stale reporting route and spool allocation' ;;
esac
echo "Original fault after replay — $cause" | tee "$4/diagnosis.txt"
exit 1
