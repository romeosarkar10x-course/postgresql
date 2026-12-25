#!/bin/sh
# Run from the repository root. Only encrypted snapshots and key escrow survive the source.
set -eu
case ${DRILL_ROWS:-100} in
    '' | *[!0-9]* | 0* | ??????*) echo 'Choose DRILL_ROWS between 1 and 99999.' >&2; exit 2 ;;
esac
export DRILL_ROWS=${DRILL_ROWS:-100}
escrow=
offsite=$(docker volume create)
trap 'docker volume rm "$offsite" ${escrow:+"$escrow"} >/dev/null' EXIT
trap 'exit 1' HUP INT TERM
escrow=$(docker volume create)
# Both mount points are owned by postgres in this image. Clusters live under /tmp.
stage() {
    docker run --rm --network none --user postgres -e DRILL_ROWS \
        -v "$offsite:/var/lib/postgresql/data:$2" -v "$escrow:/var/run/postgresql:$2" \
        -v "$PWD/fieldwork/backup-stage.sh:/stage.sh:ro" postgres:17 sh /stage.sh "$1" "${3:-}"
}
echo "Simulating source loss after one unarchived order. Initial orders=$DRILL_ROWS RPO=5000ms RTO=30000ms"
# Keep the failure clock outside both backups, like an independent incident log.
failure=$(stage source rw)
stage physical ro "$failure" &
physical=$!
status=0
stage logical ro "$failure" || status=1
wait "$physical" || status=1
exit "$status"
