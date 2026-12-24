#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
case "$1" in
    programs) set -- programs/check -v "$(realpath "$2"):/answer.sql:ro" ;;
    operations | contention | backfill | rescue | rollout) set -- "$1" ;;
    *) exit 2 ;;
esac
script=$1
shift
docker run --rm --network none --user postgres -v "$PWD/fieldwork:/fieldwork:ro" "$@" postgres:17 sh "/fieldwork/$script.sh"
