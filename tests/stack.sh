#!/bin/sh
# Inspect the normal Compose topology in a separate project, never the learner's stack.
set -eu
cd "$(dirname "$0")/.."
project=ledger-stack-$(date +%s)-$$
export TURSO_DATABASE_URL="" TURSO_AUTH_TOKEN="" LEDGER_PORT=0
stack() {
    docker compose --env-file /dev/null -p "$project" "$@"
}
trap 'stack down --volumes --rmi local' EXIT
trap 'exit 1' HUP INT TERM
stack up --build --wait --wait-timeout 120
app=$(stack ps -q app)
docker inspect "$(stack ps -q db)" "$(stack ps -q programs)" "$app" | node --input-type=module -e '
    import assert from "node:assert/strict";
    import { readFileSync } from "node:fs";
    const [db, grader, app] = JSON.parse(readFileSync(0));
    const network = c => Object.keys(c.NetworkSettings.Networks);
    const [project, image] = process.argv.slice(1);
    for (const c of [db, grader]) {
        assert.equal(c.Config.Image, image);
        assert(c.HostConfig.Memory > 0 && c.HostConfig.MemorySwap === c.HostConfig.Memory);
        assert(c.HostConfig.NanoCpus > 0 && c.HostConfig.PidsLimit > 0);
        assert(!Object.values(c.NetworkSettings.Ports).some(Boolean));
    }
    assert.deepEqual(network(db), [project + "_course"]);
    assert.deepEqual(network(grader), [project + "_grading"]);
    assert.equal(grader.Config.User, "postgres");
    assert(grader.HostConfig.ReadonlyRootfs);
    assert.match(grader.HostConfig.Tmpfs["/var/lib/postgresql/data"], /size=512m/);
    assert(grader.Mounts.every(m => m.Type === "volume" && m.Name === project + "_grading_key"));
    assert(app.Mounts.some(m => m.Name === project + "_grading_key" && !m.RW));
    assert(!grader.Config.Env.some(v => /PASSWORD=|DATABASE_URL=|TURSO/.test(v)));
' "$project" "$(sh manual/postgres-image.sh 17.12)"
for network in course grading; do
    test "$(docker network inspect -f '{{.Internal}}' "${project}_$network")" = true
done
fingerprint() {
    stack exec -T app sha256sum /run/grading/password
}
grade() {
    stack exec -T app node --input-type=module -e '
        import { gradeProgram, readProgram } from "./server/programs.ts";
        const id = "badge-priority";
        const error = await gradeProgram(id, readProgram("content", id).solution);
        if (error) throw Error(error);
    '
}
grade
before=$(fingerprint)
stack exec -T programs psql -U postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE disposable_marker"
stack exec -T db psql -U course_admin -d night_market -v ON_ERROR_STOP=1 -c "CREATE TABLE keep_marker (id int)"
stack exec -T app touch /var/lib/ledger/keep_marker
stack restart programs
stack up -d --wait --wait-timeout 60 --no-deps programs
test "$app" = "$(stack ps -q app)"
test "$before" != "$(fingerprint)"
test "$(stack exec -T programs psql -U postgres -Atc "SELECT count(*) FROM pg_database WHERE datname='disposable_marker'")" = 0
grade
stack down
stack up -d --wait --wait-timeout 120
stack exec -T db psql -U course_admin -d night_market -v ON_ERROR_STOP=1 -c "SELECT * FROM keep_marker"
stack exec -T app test -f /var/lib/ledger/keep_marker
grade
echo "Verified separate networks, password rotation, disposable grading and persistent course volumes."
