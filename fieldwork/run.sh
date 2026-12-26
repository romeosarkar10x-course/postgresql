#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
case "$1" in
    upstream)
        shift
        exec sh fieldwork/upstream.sh "$@"
        ;;
    executor)
        shift
        exec sh fieldwork/executor.sh "$@"
        ;;
    internals)
        shift
        exec sh fieldwork/internals.sh "$@"
        ;;
    portability)
        shift
        exec python3 -I fieldwork/portability.py "$@"
        ;;
    backups)
        shift
        exec sh fieldwork/backups.sh "$@"
        ;;
    move | transfer | upgrade | logical | physical)
        limit=${DRILL_TIMEOUT:-90}
        case "$limit" in
            [1-9] | [1-8][0-9] | 90) ;;
            *) exit 2 ;;
        esac
        case "${DRILL_ROWS:-}" in *[!0-9]*) exit 2 ;; esac
        case "${DRILL_FIRST:-serial}" in serial | parallel) ;; *) exit 2 ;; esac

        SOURCE_IMAGE=$(sh manual/postgres-image.sh 17.12)
        TARGET_IMAGE=$(sh manual/postgres-image.sh 18.7)
        TARGET_VOLUME=/var/lib/postgresql
        if [ "$1" = physical ]; then
            TARGET_IMAGE=$SOURCE_IMAGE
            TARGET_VOLUME=/var/lib/postgresql/data
        fi
        export SOURCE_IMAGE TARGET_IMAGE TARGET_VOLUME
        DRILL_PASSWORD=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
        project=ledger-"$1"-$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
        DRILL_SCRIPTS=$(mktemp -d /tmp/ledger-pair.XXXXXXXX)
        export DRILL_PASSWORD DRILL_SCRIPTS
        task=$1
        set -- docker compose --env-file /dev/null -p "$project" -f fieldwork/move.yaml
        case "$task" in
            physical | logical) set -- "$@" -f "fieldwork/$task.yaml" ;;
        esac
        runner=
        cleanup() {
            trap '' HUP INT TERM
            if [ -n "${runner:-}" ]; then
                kill -TERM "$runner" 2> /dev/null || true
                wait "$runner" || true
            fi
            status=0
            "$@" down --volumes || status=1
            rm -rf "$DRILL_SCRIPTS"
            [ "$status" = 0 ] || exit 1
        }
        trap 'cleanup "$@"' EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        trap 'exit 129' HUP
        cp "fieldwork/$task.sh" "$DRILL_SCRIPTS/"
        case "$task" in
            move) cp fieldwork/selective.sh "$DRILL_SCRIPTS/" ;;
            transfer) cp fieldwork/fallback.sh "$DRILL_SCRIPTS/" ;;
        esac
        chmod 755 "$DRILL_SCRIPTS"
        chmod 644 "$DRILL_SCRIPTS"/*.sh
        echo "Fieldwork project $project" >&2
        # One deadline covers Compose startup, replication and all client phases.
        timeout -k 3 "$limit" sh fieldwork/pair.sh "$task" "$@" &
        runner=$!
        result=0
        wait "$runner" || result=$?
        runner=
        exit "$result"
        ;;
    *) exec sh fieldwork/single.sh "$@" ;;
esac
