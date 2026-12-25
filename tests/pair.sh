#!/bin/sh
# Integration checks for the two-server terminal drills.
set -eu
cd "$(dirname "$0")/.."
logs=$(mktemp -d)
runner=
cleanup() {
    if [ -n "$runner" ]; then
        kill -TERM "$runner" 2> /dev/null || true
        wait "$runner" || true
    fi
    rm -rf "$logs"
}
trap cleanup EXIT
trap 'exit 1' INT HUP TERM
project() {
    sed -n 's/^Fieldwork project //p' "$logs/output"
}
removed() {
    cat "$logs/output"
    name=$(project)
    [ -n "$name" ]
    filter="label=com.docker.compose.project=$name"
    containers=$(docker ps -aq --filter "$filter")
    networks=$(docker network ls -q --filter "$filter")
    volumes=$(docker volume ls -q --filter "$filter")
    [ -z "$containers$networks$volumes" ]
}

export PGPASSWORD=host-canary DRILL_PASSWORD=host-canary DRILL_TIMEOUT=90
./fieldwork/run.sh transfer > "$logs/output" 2>&1 &
runner=$!
for attempt in $(seq 1 100); do
    if [ -n "$(project)" ]; then
        ids=$(docker ps -q --filter "label=com.docker.compose.project=$(project)")
        if [ "$(echo "$ids" | wc -l)" = 3 ]; then break; fi
    fi
    sleep .1
done
[ "$(docker network inspect -f '{{.Internal}}' "$(project)_default")" = true ]
docker inspect $ids | node --input-type=module -e '
    import assert from "node:assert/strict";
    import { readFileSync, readdirSync } from "node:fs";
    const servers = JSON.parse(readFileSync(0));
    assert.equal(servers.length, 3);
    for (const { Config, HostConfig, Mounts, NetworkSettings } of servers) {
        const service = Config.Labels["com.docker.compose.service"];
        const source = service === "source";
        const client = service === "client";
        assert.equal(Config.Image, process.argv[source ? 1 : 2]);
        assert.equal(Config.User, "postgres");
        assert(!Config.Env.some(v => v.includes("host-canary")));
        assert.deepEqual(Object.keys(NetworkSettings.Networks), [process.argv[3]]);
        assert(!Object.keys(HostConfig.PortBindings ?? {}).length);
        assert(HostConfig.ReadonlyRootfs);
        assert.equal(HostConfig.NanoCpus, 2e9);
        assert.equal(HostConfig.Memory, 1280 * 1024 ** 2);
        assert.equal(HostConfig.MemorySwap, HostConfig.Memory);
        assert.equal(HostConfig.PidsLimit, 96);
        assert.equal(HostConfig.LogConfig.Type, "none");
        const volume = source ? "/var/lib/postgresql/data" : "/var/lib/postgresql";
        assert.match(HostConfig.Tmpfs[volume], client ? /size=1m/ : /size=1024m/);
        assert.equal(Mounts.length, client ? 1 : 0);
        if (client) {
            assert.match(HostConfig.Tmpfs["/work"], /size=256m/);
            const [mount] = Mounts;
            assert.equal(mount.Type, "bind");
            assert(!mount.RW);
            assert.equal(mount.Destination, "/fieldwork");
            assert.deepEqual(readdirSync(mount.Source).sort(), ["fallback.sh", "transfer.sh"]);
            console.log(mount.Source);
        }
    }
' "$(sh manual/postgres-image.sh 17.12)" "$(sh manual/postgres-image.sh 18.7)" "$(project)_default" > "$logs/path"
kill -TERM "$runner"
status=0
wait "$runner" || status=$?
runner=
removed
[ "$status" = 143 ]
[ ! -e "$(cat "$logs/path")" ]

status=0
DRILL_TIMEOUT=1 ./fieldwork/run.sh physical > "$logs/output" 2>&1 || status=$?
removed
[ "$status" = 124 ]
for rows in 10000 12345; do
    for task in move transfer physical logical upgrade; do
        status=0
        DRILL_ROWS=$rows ./fieldwork/run.sh "$task" > "$logs/output" 2>&1 || status=$?
        removed
        [ "$status" = 0 ]
        case "$task" in
            move) grep -q "Reader checks passed .* $rows|" "$logs/output" ;;
            transfer) grep -q "retry produced one order (id=$((rows + 4)))" "$logs/output" ;;
            physical) grep -q "Verified $((rows + 2)) unique payments" "$logs/output" ;;
            logical) grep -q 'Source remains fenced' "$logs/output" ;;
            upgrade) grep -q 'Fallback verified' "$logs/output" ;;
        esac
    done
done
echo 'Verified two-server limits, interruption, timeout, cleanup and two runs of each task.'
