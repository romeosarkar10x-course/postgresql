const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { Client } = require("pg");

async function connect(mode) {
    const route = mode === "direct" ? {} : { port: 6432, database: mode };
    const client = new Client({ ...route, user: "clerk", connectionTimeoutMillis: 3000, query_timeout: 3000 });
    await client.connect();
    return client;
}

async function one(client, query, values) {
    const { rows } = await client.query(query, values);
    assert.equal(rows.length, 1);
    return rows[0];
}

const state = `SELECT pg_backend_pid() AS pid, nullif(current_setting('desk.tenant',true),'') AS tenant,
    to_regclass('pg_temp.bag') IS NOT NULL AS temp,
    EXISTS (SELECT FROM pg_prepared_statements WHERE name='fare') AS prepared,
    EXISTS (SELECT FROM pg_locks WHERE pid=pg_backend_pid() AND locktype='advisory') AS locked`;
const named = (n) => ({ name: "lookup", text: `SELECT $1::int + ${n} AS total`, values: [40] });

async function checkTenants(client, observer, pid) {
    for (const tenant of ["blue", "red", null, "missing", "blue"]) {
        const actual = await client.query("SELECT pg_backend_pid() AS pid, ticket FROM visible($1) ORDER BY ticket", [
            tenant,
        ]);
        const expected = await observer.query(
            "SELECT $2::int AS pid, ticket FROM tickets WHERE owner=$1 ORDER BY ticket",
            [tenant, pid],
        );
        assert.deepEqual(actual.rows, expected.rows, "Expected only the requested tenant's tickets after reuse.");
    }
}

async function compare(mode, observer) {
    const shared = mode === "transaction" || mode === "statement";
    const a = await connect(mode);
    const { pid } = await one(a, state);
    await a.query("SET desk.tenant = 'red'");
    await a.query("CREATE TEMP TABLE bag AS SELECT 99 AS ticket");
    await a.query("PREPARE fare AS SELECT 31 AS cents");
    await a.query("SELECT pg_advisory_lock(77)");
    const dirty = { pid, tenant: "red", temp: true, prepared: true, locked: true };
    assert.deepEqual(await one(a, state), dirty);
    assert.equal((await one(observer, "SELECT pg_try_advisory_lock(77) AS free")).free, false);
    assert.deepEqual(await one(a, named(2)), { total: 42 });
    if (!shared) await a.end();

    const b = await connect(mode);
    const next = await one(b, state);
    assert.equal(next.pid === pid, mode !== "direct");
    assert.deepEqual(
        next,
        shared ? dirty : { pid: next.pid, tenant: null, temp: false, prepared: false, locked: false },
    );
    assert.deepEqual(await one(b, named(3)), { total: 43 });
    // Probe the inherited setting before any cleanup in the shared modes.
    if (!shared) await b.query("SET desk.tenant = 'red'");
    await checkTenants(b, observer, next.pid);
    console.log(mode, "isolated after reuse");
    if (shared) {
        assert.deepEqual(await one(b, "TABLE bag"), { ticket: 99 });
        assert.deepEqual(await one(b, "EXECUTE fare"), { cents: 31 });
        assert.deepEqual(await one(a, named(2)), { total: 42 });
        await a.end();
    }
    await b.query("DISCARD ALL");
    assert.equal((await one(observer, "SELECT pg_try_advisory_lock(77) AS free")).free, true);
    await observer.query("SELECT pg_advisory_unlock(77)");
    console.log(`${mode} ${pid} -> ${next.pid}, ${shared ? "inherited" : "clean"}, named 42/43`);

    if (mode !== "statement") {
        for (const end of ["COMMIT", "ROLLBACK"]) {
            await b.query("BEGIN");
            await b.query("SET LOCAL desk.tenant = 'blue'");
            await b.query("CREATE TEMP TABLE bag(ticket int) ON COMMIT DROP");
            await b.query("SELECT pg_advisory_xact_lock(77)");
            assert.deepEqual(await one(b, state), {
                ...next,
                tenant: "blue",
                temp: true,
                prepared: false,
                locked: true,
            });
            await b.query(end);
            assert.deepEqual(await one(b, state), {
                pid: next.pid,
                tenant: null,
                temp: false,
                prepared: false,
                locked: false,
            });
        }
        console.log(mode, "local state cleared on commit and rollback");
    }
    if (mode === "statement") {
        // PgBouncer closes this frontend on BEGIN.
        const disconnected = new Promise((resolve) => b.once("end", resolve));
        b.on("error", () => {});
        await assert.rejects(b.query("BEGIN"), /transaction blocks not allowed in statement pooling mode/i);
        await disconnected;
        console.log(mode, "BEGIN rejected");
        return;
    }
    await b.end();
}

async function main() {
    const observer = await connect("direct");
    await observer.query("CREATE TABLE tickets(owner text, ticket int PRIMARY KEY)");
    const data = process.argv[2] === "harbour" ? ["red", "blue", "red"] : ["blue", "red", "blue", "blue", null];
    await observer.query("INSERT INTO tickets SELECT * FROM unnest($1::text[]) WITH ORDINALITY", [data]);
    await observer.query(readFileSync("/answer.sql", "utf8"));
    for (const mode of ["direct", "session", "transaction", "statement"]) await compare(mode, observer);
    await observer.end();
}
main().catch((error) => {
    console.error(error);
    process.exit(1);
});
