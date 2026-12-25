#!/bin/sh
# Run from the repository root. Accept task inputs only, never Docker flags.
set -eu
image=$(sh manual/postgres-image.sh 17.12)
limit=${DRILL_TIMEOUT:-90}
case "$limit" in
    [1-9] | [1-8][0-9] | 90) ;;
    *) exit 2 ;;
esac
script=$1
shift
case "$script" in
    availability | connections | corruption | monitoring | rollout | operations | contention | backfill | rescue | benchmark | recovery)
        set --
        ;;
    programs | project)
        [ -f "${1:-}" ] || exit 2
        answer=$1
        if [ "$script" = project ]; then
            script=projects/assess
            set -- "$2" "$3"
        else
            script=programs/check
            set --
        fi
        ;;
    *) exit 2 ;;
esac

name=ledger-single-$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
scratch=$(mktemp -d /tmp/ledger-single.XXXXXXXX)
cleanup() {
    trap '' HUP INT TERM
    # The ID comes from this invocation alone, even if creation was interrupted.
    if [ -s "$scratch/id" ]; then
        id=$(cat "$scratch/id")
        docker rm -fv "$id" > /dev/null 2>&1 || {
            remaining=$(docker ps -aq --filter "id=$id")
            [ -z "$remaining" ] || exit 1
        }
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

set -- "$image" timeout -k 3 "$limit" sh "/fieldwork/$script.sh" "$@"
case "$script" in
    benchmark)
        for fixture in seed scale; do
            set -- --mount "type=bind,src=$PWD/db/$fixture.sql,dst=/fixtures/$fixture.sql,readonly" "$@"
        done
        ;;
    recovery)
        case "${TARGET:-market_closed}" in
            market_closed | late_boat) set -- -e "TARGET=${TARGET:-market_closed}" "$@" ;;
            *) exit 2 ;;
        esac
        ;;
    programs/check | projects/assess)
        # A regular file snapshot keeps host paths and special files out of Docker.
        head -c 131072 < "$answer" > "$scratch/answer.sql"
        [ "$(wc -c < "$scratch/answer.sql")" -lt 131072 ] || exit 2
        chmod 644 "$scratch/answer.sql"
        set -- --mount "type=bind,src=$scratch/answer.sql,dst=/answer.sql,readonly" "$@"
        ;;
    availability | connections | corruption | monitoring | rollout)
        case "${DRILL_ROWS:-}" in
            *[!0-9]*) exit 2 ;;
        esac
        set -- -e "DRILL_ROWS=${DRILL_ROWS:-}" "$@"
        ;;
esac

# Mask the image's declared VOLUME so Docker cannot allocate an uncapped disk.
docker create --rm --cidfile "$scratch/id" --name "$name" --pull never --platform linux/amd64 \
    --user postgres --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
    --cpus 2 --memory 1280m --memory-swap 1280m --pids-limit 96 --shm-size 32m --log-driver none \
    --tmpfs /tmp:size=1024m,mode=0700,uid=999,gid=999,nosuid,nodev,noexec \
    --tmpfs /var/lib/postgresql/data:size=1m,nosuid,nodev,noexec -w /tmp -e HOME=/tmp \
    --mount "type=bind,src=$PWD/fieldwork/cluster.sh,dst=/fieldwork/cluster.sh,readonly" \
    --mount "type=bind,src=$PWD/fieldwork/$script.sh,dst=/fieldwork/$script.sh,readonly" \
    "$@" > /dev/null
echo "Fieldwork container $name" >&2
# wait is interruptible even when the calling terminal targets just this shell.
docker start -a "$(cat "$scratch/id")" &
wait "$!"
