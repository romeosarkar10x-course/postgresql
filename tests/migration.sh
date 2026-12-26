#!/bin/sh
# Real, opt-in Docker-socket integration test. Never load the course .env or share its volumes.
set -eu
cd "$(dirname "$0")/.."
node --test lab-manager/*.test.mjs
project="ledger-lab-qa-$(date +%s)-$$"
export TURSO_DATABASE_URL="" TURSO_AUTH_TOKEN="" LEDGER_PORT=0 LAB_IDLE_SECONDS=20 LAB_REHEARSAL_SECONDS=90
compose_lab() {
    docker compose --env-file /dev/null -p "$project" -f compose.yaml -f compose.labs.yaml "$@"
}
trap 'compose_lab down --volumes --rmi local' EXIT
docker build --network none -t ledger-compare:17-18 - < fieldwork/compare.Dockerfile
assert_clean() {
    filter=label=org.nightmarket.namespace=$project
    containers=$(docker ps -aq --filter "$filter")
    networks=$(docker network ls -q --filter "$filter")
    volumes=$(docker volume ls -q --filter "$filter")
    test -z "$containers$networks$volumes"
}
manager_request() {
    compose_lab exec -T lab-manager node --input-type=module -e '
        const [path, mode] = process.argv.slice(1);
        const response = await fetch("http://127.0.0.1:9000/" + path, {
            method: "POST",
            body: JSON.stringify(path === "rehearse" ? {template: "compare", retest: false} : {}),
            signal: AbortSignal.timeout(100000),
        });
        const data = await response.json();
        if (!response.ok) throw Error(data.error);
        if (mode === "timeout") {
            const r = data.rehearsal;
            if (data.error !== "Rehearsal timed out." || r.verified || !r.cleanedUp ||
                !r.cleanup.some(line => line.includes("client container"))) throw Error("Missing timeout cleanup");
        } else if (path === "verify") {
            const event = data.evidence.events.at(-1);
            if (data.passed !== (mode === "pass") || (mode !== "pass" && !event.outcome.includes(mode)))
                throw Error("Unexpected verification result: " + event.outcome);
        } else if (!data.running) throw Error("Migration did not start");
    ' "$@"
}
wait_manager() {
    for attempt in $(seq 1 60); do
        if compose_lab exec -T lab-manager node -e '
            fetch("http://127.0.0.1:9000/status").then(r => process.exit(+!r.ok)).catch(() => process.exit(1))
        '; then return; fi
        sleep .25
    done
    return 1
}
# Force the actual manager deadline while pg_upgrade is still building its fixture.
LAB_REHEARSAL_SECONDS=1 compose_lab up --build --wait lab-manager
wait_manager
manager_request rehearse timeout
assert_clean
# SIGKILL bypasses shutdown handlers. Startup must remove the abandoned private network and shop.
manager_request start
test "$(docker ps -q --filter "label=org.nightmarket.namespace=$project" | wc -l)" -eq 3
compose_lab kill -s SIGKILL lab-manager
compose_lab start lab-manager
wait_manager
assert_clean
echo "Verified rehearsal deadline and startup cleanup after SIGKILL."
compose_lab up --build --wait --wait-timeout 120
node tests/rehearsals.ts "http://$(compose_lab port app 8000)"
node tests/migration.ts "http://$(compose_lab port app 8000)"

assert_clean

# Stop the manager with a live shop. Check the learner containers before shutdown.
manager_request start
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
# Inject faults only into this run's disposable destination, outside the learner console.
test "$(docker inspect -f '{{index .Config.Labels "org.nightmarket.namespace"}}' "$prefix-destination")" = "$project"
docker exec "$prefix-client" pg_dump -h source -d shop -Fc -f shop.dump
docker exec "$prefix-client" pg_restore -h destination -d shop -1 shop.dump
manager_request verify pass
destination_sql() {
    docker exec "$prefix-client" psql -X -v ON_ERROR_STOP=1 -h destination -d shop -c "$1"
}
destination_sql 'ALTER TABLE order_items SET UNLOGGED'
manager_request verify columns
destination_sql 'ALTER TABLE order_items SET LOGGED'
# A restored table can look intact and still refuse every checkout.
destination_sql 'CREATE RULE skip_lines AS ON INSERT TO order_items DO INSTEAD NOTHING'
manager_request verify 'checkout probe'
destination_sql 'DROP RULE skip_lines ON order_items'
manager_request verify pass
compose_lab stop lab-manager
assert_clean
echo "Verified isolated migration containers and cleanup on manager shutdown."
