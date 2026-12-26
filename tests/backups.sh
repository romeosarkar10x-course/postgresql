#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
log=$(mktemp)
trap 'rm -f "$log"' EXIT
run() {
    rows=$1
    fault=$2
    status=0
    DRILL_ROWS=$rows ./fieldwork/run.sh backups "$release" "$fault" > "$log" 2>&1 || status=$?
    cat "$log"
    project=$(sed -n 's/^Fieldwork project //p' "$log")
    [ -n "$project" ]
    containers=$(docker ps -aq --filter "name=$project")
    volumes=$(docker volume ls -q --filter "name=$project")
    [ -z "$containers$volumes" ]
    if [ "$fault" = delayed ]; then
        [ "$(grep -Fc 'RPO=missed' "$log")" = 2 ]
    elif [ "$fault" != none ]; then
        [ "$status" = 1 ]
        if grep -Fq 'clerk_rows=' "$log"; then exit 1; fi
        case "$fault" in
            wrong-key) [ "$(grep -Fc 'Cannot decrypt current.gpg with recovery key.' "$log")" = 2 ] ;;
            changed-row)
                for method in logical physical; do grep -Fxq "$method row digest mismatch." "$log"; done
                ;;
            missing-dump) grep -Fxq 'Retention blocked. Missing current. Oldest preserved.' "$log" ;;
        esac
        return
    fi
    [ "$status" = 0 ]
    grep -Fq 'Retained previous and current. Expired oldest. Archived encrypted WAL' "$log"
    grep -Fxq 'Previous encrypted dump restored and checked.' "$log"
    grep -Fq 'backup successfully verified' "$log"
    for method in logical physical; do
        grep -Fxq "$release $method recovered escrow key and decrypted current." "$log"
        expected=$rows
        if [ "$method" = physical ]; then expected=$((rows + 1)); fi
        awk -v n="$expected" -v method="$method" -v lost="$((rows + 2 - expected))" '
            $1 == method && $2 == "clerk_rows=" n && $3 == "total_cents=" (n*(n+1)/2) &&
            $4 == "constraints=passed" && $5 == "digest=passed" && $7 == "lost_orders=" lost &&
            $6 ~ /^next_id=[0-9]+$/ && $8 ~ /^loss_window_ms=[0-9]+$/ && $10 ~ /^elapsed_ms=[0-9]+$/ {
                sub(/^next_id=/,"",$6); sub(/^loss_window_ms=/,"",$8); sub(/^elapsed_ms=/,"",$10)
                if ($6+0 > n && $9 == "RPO=" ($8+0 <= 5000 ? "met" : "missed") &&
                   $11 == "RTO=" ($10+0 <= 30000 ? "met" : "missed")) ok=1
            }
            END {exit !ok}' "$log"
    done
}
for release in 17.12 18.7; do
    run 1 none
    run 7500 none
    run 40 delayed
    for fault in wrong-key changed-row missing-dump; do run 40 "$fault"; done
done
