#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
log=$(mktemp)
cleanup() {
    if [ -n "${runner:-}" ]; then
        kill -TERM "$runner" 2> /dev/null || true
        wait "$runner" || true
    fi
    cat "$log"
    rm -f "$log"
}
runner=
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
name() {
    sed -n 's/^Fieldwork [^ ]* //p' "$log"
}
removed() {
    project=$(name)
    [ -n "$project" ]
    containers=$(docker ps -aq --filter "name=$project")
    volumes=$(docker volume ls -q --filter "name=$project")
    networks=$(docker network ls -q --filter "name=$project")
    [ -z "$containers$volumes$networks" ]
}
export DRILL_TIMEOUT=90 DRILL_ROWS=7500
for task in backups compare; do
    suffix=
    if [ "$task" = backups ]; then suffix=-source; fi
    : > "$log"
    ./fieldwork/run.sh "$task" > "$log" 2>&1 &
    runner=$!
    for attempt in $(seq 1 300); do
        project=$(name)
        if [ -n "$project" ] && [ "$(docker ps -q --filter "name=^/$project$suffix$")" ]; then break; fi
        sleep .1
    done
    [ "$(docker inspect -f '{{.State.Running}} {{.HostConfig.NetworkMode}} {{.HostConfig.ReadonlyRootfs}}' "$project$suffix")" = 'true none true' ]
    if [ "$task" = backups ]; then
        for item in offsite:128m escrow:1m; do
            docker volume inspect -f '{{.Options.type}} {{.Options.o}}' "$project-${item%:*}" | grep -F "tmpfs size=${item#*:},"
        done
    fi
    kill -TERM "$runner"
    status=0
    wait "$runner" || status=$?
    runner=
    removed
    [ "$status" = 143 ]
    status=0
    set -- "$task"
    if [ "$task" = backups ]; then set -- backups 17.12 delayed; fi
    DRILL_TIMEOUT=1 ./fieldwork/run.sh "$@" > "$log" 2>&1 || status=$?
    removed
    [ "$status" = 124 ]
    for rows in 7500 12345; do
        DRILL_ROWS=$rows ./fieldwork/run.sh "$task" > "$log" 2>&1
        removed
        if [ "$task" = backups ]; then
            grep -F 'backup successfully verified' "$log"
            grep "logical clerk_rows=$rows .*constraints=passed .*lost_orders=2 " "$log"
            grep "physical clerk_rows=$((rows + 1)) .*constraints=passed .*lost_orders=1 " "$log"
        else
            grep -F "upgraded on PostgreSQL 18, $rows rows" "$log"
            grep -F 'Rollback verified on 17.' "$log"
        fi
    done
    echo "$task interruption, timeout, cleanup and two fresh runs verified."
done
: > "$log"
