#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
case "$1" in
    compare)
        image=$(docker build --quiet --network none - < fieldwork/compare.Dockerfile)
        exec docker run --rm --network none --user postgres -e DRILL_ROWS \
            -v "$PWD/fieldwork:/fieldwork:ro" "$image" bash /fieldwork/compare.sh
        ;;
    physical)
        project="ledger-physical-$(date +%s)-$$"
        DRILL_PASSWORD=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
        export DRILL_PASSWORD
        physical() {
            docker compose --env-file /dev/null -p "$project" -f fieldwork/physical.yaml "$@"
        }
        trap 'physical down --volumes' EXIT
        trap 'exit 1' HUP INT TERM
        physical up -d --wait source client
        physical exec -T -u postgres source sh -ec '
            echo "host replication postgres samenet scram-sha-256" >> "$PGDATA/pg_hba.conf"
            pg_ctl -D "$PGDATA" reload'
        physical up -d --wait destination || {
            physical logs destination
            exit 1
        }
        physical exec -T client bash /physical.sh drain
        physical stop source
        [ "$(physical ps --status exited --services source)" = source ]
        physical exec -T client bash /physical.sh promote
        exit 0
        ;;
    backups) exec sh fieldwork/backups.sh ;;
    move | transfer | upgrade | logical)
        # A unique project keeps cleanup separate from the course and other rehearsals.
        project="ledger-move-$(date +%s)-$$"
        DRILL_PASSWORD=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
        export DRILL_PASSWORD
        overlay=
        if [ "$1" = logical ]; then overlay="-f fieldwork/logical.yaml"; fi
        move_compose() {
            docker compose --env-file /dev/null -p "$project" -f fieldwork/move.yaml $overlay "$@"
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
