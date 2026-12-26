#!/bin/sh
# Shared limits for network-free terminal containers.
offline_memory=1280m
offline_pids=96
limit=${DRILL_TIMEOUT:-90}
case "$limit" in
    [1-9] | [1-8][0-9] | 90) ;;
    *) exit 2 ;;
esac

create_offline() {
    docker create --pull never --platform linux/amd64 -w /tmp -e HOME=/tmp \
        --user postgres --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
        --cpus 2 --memory "$offline_memory" --memory-swap "$offline_memory" --pids-limit "$offline_pids" --shm-size 32m --log-driver none \
        --tmpfs /tmp:size=1024m,mode=0700,uid=999,gid=999,nosuid,nodev,noexec \
        "$@" > /dev/null
}
