#!/bin/sh
# Real, opt-in Docker-socket integration test. Never load the course .env or share its volumes.
set -eu
cd "$(dirname "$0")/.."
node --test lab-manager/*.test.mjs
project="ledger-lab-qa-$(date +%s)-$$"
export TURSO_DATABASE_URL="" TURSO_AUTH_TOKEN="" LEDGER_PORT=0 LAB_IDLE_SECONDS=20
compose_lab() {
    docker compose --env-file /dev/null -p "$project" -f compose.yaml -f compose.labs.yaml "$@"
}
trap 'compose_lab down --volumes --rmi local' EXIT
docker build --network none -t ledger-compare:17-18 - < fieldwork/compare.Dockerfile
compose_lab up --build --wait --wait-timeout 120
node tests/rehearsals.ts "http://$(compose_lab port app 8000)"
node tests/migration.ts "http://$(compose_lab port app 8000)"
assert_clean() {
    filter=label=org.nightmarket.namespace=$project
    containers=$(docker ps -aq --filter "$filter")
    networks=$(docker network ls -q --filter "$filter")
    volumes=$(docker volume ls -q --filter "$filter")
    test -z "$containers$networks$volumes"
}
assert_clean

# Stop the manager with a live shop. Check the learner containers before shutdown.
compose_lab exec -T lab-manager node --input-type=module -e '
    const response = await fetch("http://127.0.0.1:9000/start", {method: "POST"});
    if (!response.ok || !(await response.json()).running) throw Error("Migration did not start");
'
prefix=ledger-migration-$project
docker inspect "$prefix-source" "$prefix-destination" "$prefix-client" | node --input-type=module -e '
    import assert from "node:assert/strict";
    import { readFileSync } from "node:fs";
    const containers = JSON.parse(readFileSync(0));
    assert.equal(containers.length, 3);
    for (const { Config, HostConfig, Mounts } of containers) {
        assert.equal(Config.Image, process.argv[Config.Hostname === "source" ? 2 : 3]);
        assert.equal(Config.User, "postgres");
        assert.equal(HostConfig.NetworkMode, process.argv[1]);
        assert(HostConfig.ReadonlyRootfs && HostConfig.Memory > 0 && HostConfig.MemorySwap === HostConfig.Memory);
        assert(HostConfig.NanoCpus > 0 && HostConfig.PidsLimit > 0);
        assert(Mounts.every(m => m.Type === "tmpfs"));
        assert(!Config.Env.some(v => v.includes("local-course-only")));
    }
' "$(docker network inspect -f '{{.Id}}' "$prefix")" "$(sh manual/postgres-image.sh 17.12)" "$(sh manual/postgres-image.sh 18.7)"
test "$(docker network inspect -f '{{.Internal}}' "$prefix")" = true
compose_lab stop lab-manager
assert_clean
echo "Verified isolated migration containers and cleanup on manager shutdown."
