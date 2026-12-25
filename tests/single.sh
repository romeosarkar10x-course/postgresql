#!/bin/sh
# Integration checks for the offline PostgreSQL 17 fieldwork runner.
set -eu
cd "$(dirname "$0")/.."
logs=$(mktemp -d)
cleanup() {
    if [ -n "${runner:-}" ]; then
        kill -TERM "$runner" 2> /dev/null || true
        wait "$runner" || true
    fi
    rm -rf "$logs"
}
trap cleanup EXIT
trap 'exit 1' INT HUP TERM
image=$(sh manual/postgres-image.sh 17.12)
docker image inspect "$image" > /dev/null
docker compose --env-file /dev/null --profile fieldwork config --images | grep -Fx "$image"
# Withhold temporary storage. The cluster guard must reject this before initdb.
status=0
docker run --pull never --rm -i --network none --read-only --user postgres --cap-drop ALL \
    --cpus 1 --memory 128m --memory-swap 128m --pids-limit 16 --tmpfs /var/lib/postgresql/data:size=1m \
    "$image" timeout -k 1 5 sh < fieldwork/cluster.sh > "$logs/guard" 2>&1 || status=$?
[ "$status" = 1 ]
grep -F 'Expected read-only root and temporary /tmp mount.' "$logs/guard"
export PGPASSWORD=host-canary DRILL_TIMEOUT=90
echo "SET statement_timeout=0; SELECT pg_sleep(30)" > "$logs/slow.sql"
name() {
    sed -n 's/^Fieldwork container //p' "$logs/output"
}
removed() {
    cat "$logs/output"
    [ -n "$(name)" ]
    left=$(docker ps -aq --filter "name=^/$(name)$")
    [ -z "$left" ]
}

./fieldwork/run.sh programs "$logs/slow.sql" > "$logs/output" 2>&1 &
runner=$!
for attempt in $(seq 1 100); do
    if [ -n "$(name)" ] && [ "$(docker inspect -f '{{.State.Running}}' "$(name)")" = true ]; then break; fi
    sleep .1
done
docker inspect "$(name)" | node --input-type=module -e '
    import assert from "node:assert/strict";
    import { readFileSync } from "node:fs";
    const [container] = JSON.parse(readFileSync(0));
    const { Config, HostConfig, Mounts } = container;
    assert.equal(Config.Image, process.argv[1]);
    assert.equal(Config.User, "postgres");
    assert(!Config.Env.some(v => v.includes("host-canary")));
    assert.equal(HostConfig.NetworkMode, "none");
    assert(HostConfig.ReadonlyRootfs);
    assert.equal(HostConfig.NanoCpus, 2e9);
    assert.equal(HostConfig.Memory, 1280 * 1024 ** 2);
    assert.equal(HostConfig.MemorySwap, HostConfig.Memory);
    assert.equal(HostConfig.PidsLimit, 96);
    assert.match(HostConfig.Tmpfs["/tmp"], /size=1024m/);
    assert.match(HostConfig.Tmpfs["/var/lib/postgresql/data"], /size=1m/);
    assert(Mounts.every(m => m.Type === "bind" && !m.RW));
    assert.deepEqual(Mounts.map(m => m.Destination).sort(),
        ["/answer.sql", "/fieldwork/cluster.sh", "/fieldwork/programs/check.sh"]);
' "$image"
kill -TERM "$runner"
status=0
wait "$runner" || status=$?
runner=
removed
[ "$status" = 143 ]

status=0
DRILL_TIMEOUT=1 ./fieldwork/run.sh programs "$logs/slow.sql" > "$logs/output" 2>&1 || status=$?
removed
[ "$status" = 124 ]
for attempt in 1 2; do
    ./fieldwork/run.sh programs fieldwork/programs/reference.sql > "$logs/output" 2>&1
    removed
    grep -q 'audit checks passed' "$logs/output"
done
echo 'Verified limits, interruption, timeout, cleanup and two fresh program runs.'
