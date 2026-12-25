#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
case "$1" in
    backups) exec sh fieldwork/backups.sh ;;
    move | transfer | upgrade)
        # A unique project keeps cleanup separate from the course and other rehearsals.
        project="ledger-move-$(date +%s)-$$"
        DRILL_PASSWORD=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
        export DRILL_PASSWORD
        move_compose() {
            docker compose --env-file /dev/null -p "$project" -f fieldwork/move.yaml "$@"
        }
        trap 'move_compose down --volumes' EXIT
        trap 'exit 1' HUP INT TERM
        move_compose up -d --wait source destination
        move_compose run --rm -T client "/fieldwork/$1.sh"
        exit 0
        ;;
    availability | connections | corruption | monitoring | rollout) set -- "$1" -e DRILL_ROWS ;;
    programs) set -- programs/check -v "$(realpath "$2"):/answer.sql:ro" ;;
    operations | contention | backfill | rescue) set -- "$1" ;;
    *) exit 2 ;;
esac
script=$1
shift
docker run --rm --network none --user postgres -v "$PWD/fieldwork:/fieldwork:ro" "$@" postgres:17 sh "/fieldwork/$script.sh"
