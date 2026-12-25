#!/bin/sh
# Run from the repository root. Only encrypted snapshots and key escrow survive the source.
set -eu
. fieldwork/offline.sh
case ${DRILL_ROWS:-100} in
    '' | *[!0-9]* | 0* | ??????*)
        echo 'Choose DRILL_ROWS between 1 and 99999.' >&2
        exit 2
        ;;
esac
rows=${DRILL_ROWS:-100}
image=$(sh manual/postgres-image.sh 17.12)
docker image inspect "$image" > /dev/null
project=ledger-backups-$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
label=org.nightmarket.backup=$project
clock=$(mktemp)
cleanup() {
    trap '' INT HUP TERM
    rm -f "$clock"
    ids=$(docker ps -aq --filter "label=$label")
    if [ -n "$ids" ]; then docker rm -fv $ids > /dev/null; fi
    volumes=$(docker volume ls -q --filter "label=$label")
    if [ -n "$volumes" ]; then docker volume rm $volumes > /dev/null; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

storage() {
    docker volume create --label "$label" --driver local --opt type=tmpfs --opt device=tmpfs \
        --opt "o=size=$2,uid=999,gid=999,mode=0700,nosuid,nodev,noexec" "$project-$1" > /dev/null
}
stage() {
    role=$1
    access=,readonly
    if [ "$role" = source ]; then access=; fi
    if [ "$role" = keeper ]; then
        set -- "$image" sleep "$((limit * 2 + 30))"
    else
        set -- -e "DRILL_ROWS=$rows" --mount "type=bind,src=$PWD/fieldwork/backup-stage.sh,dst=/stage.sh,readonly" \
            "$image" timeout -k 3 "$limit" sh /stage.sh "$role" "${2:-}"
    fi
    create_offline --label "$label" --name "$project-$role" \
        --mount "type=volume,src=$project-offsite,dst=/var/lib/postgresql/data,volume-nocopy$access" \
        --mount "type=volume,src=$project-escrow,dst=/var/run/postgresql,volume-nocopy$access" "$@"
}
echo "Fieldwork project $project" >&2
storage offsite 128m
storage escrow 1m
# A local tmpfs volume disappears at last unmount. Hold both read-only across source removal.
stage keeper
docker start "$project-keeper" > /dev/null
echo "Simulating source loss after one unarchived order. Initial orders=$rows RPO=5000ms RTO=30000ms"
stage source
docker start -a "$project-source" > "$clock" &
source_pid=$!
wait "$source_pid"
failure=$(cat "$clock")
docker rm "$project-source" > /dev/null
stage physical "$failure"
stage logical "$failure"
docker start -a "$project-physical" &
physical=$!
docker start -a "$project-logical" &
logical=$!
status=0
wait "$logical" || status=$?
wait "$physical" || status=$?
exit "$status"
