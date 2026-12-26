const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { createServer } = require("node:http");
const { once } = require("node:events");
const { Worker, isMainThread, parentPort } = require("node:worker_threads");
const { Client, Pool, types } = require("pg");

// Keep the six fractional digits that a JavaScript Date would truncate.
types.setTypeParser(types.builtins.TIMESTAMPTZ, (value) => value);
const clerk = { user: "clerk", statement_timeout: 500, connectionTimeoutMillis: 1500, options: "-c timezone=UTC" };

async function migrate() {
    const client = new Client(clerk);
    await client.connect();
    try {
        await client.query("BEGIN");
        await client.query("CREATE TABLE IF NOT EXISTS migrations(version int PRIMARY KEY)");
        const steps = [
            "CREATE TABLE tickets(id int PRIMARY KEY, note text, amount numeric(24,6), booked timestamptz)",
            "ALTER TABLE tickets ADD ready boolean NOT NULL DEFAULT false",
        ];
        let applied = 0;
        for (const [index, sql] of steps.entries()) {
            const { rowCount } = await client.query("INSERT INTO migrations VALUES ($1) ON CONFLICT DO NOTHING", [
                index + 1,
            ]);
            if (rowCount) {
                await client.query(sql);
                applied++;
            }
        }
        await client.query("COMMIT");
        return applied;
    } finally {
        await client.end();
    }
}

async function work() {
    const client = new Client({ ...clerk, application_name: "dispatch" });
    await client.connect();
    parentPort.postMessage("online");
    parentPort.on("message", async (command) => {
        if (command === "stop") {
            await client.end();
            parentPort.close();
            return;
        }
        const { rows } = await client.query("UPDATE tickets SET ready=true WHERE NOT ready RETURNING id");
        parentPort.postMessage(rows.map((row) => row.id).sort((a, b) => a - b));
    });
}

async function book(query, ticket) {
    const { id, note, amount, booked } = ticket;
    await query("BEGIN");
    try {
        const [start] = await query("SELECT pg_backend_pid() pid, pg_current_xact_id() xid");
        const [row] = await query(
            `INSERT INTO tickets(id,note,amount,booked) VALUES ($1,$2,$3,$4)
            RETURNING pg_backend_pid() pid, pg_current_xact_id() xid, id,note,amount,booked`,
            [id, note, amount, booked],
        );
        assert.equal(row.pid, start.pid);
        assert.equal(row.xid, start.xid);
        if (ticket.fail) await query("SELECT 1/0");
        await query("COMMIT");
        return row;
    } catch (error) {
        await query("ROLLBACK");
        throw error;
    }
}

function serve(pool) {
    return createServer(async (req, res) => {
        let queries = 0;
        function send(status, data) {
            res.writeHead(status, { "Content-Type": "application/json" });
            res.end(JSON.stringify({ queries, data }));
        }
        // No await between checking the queue and joining it.
        if (pool.waitingCount >= 1) return send(503, "queue full");
        let client;
        try {
            client = await pool.connect();
            const query = async (sql, params) => {
                queries++;
                return (await client.query(sql, params)).rows;
            };
            if (req.method === "POST" && req.url === "/tickets") {
                let body = "";
                for await (const chunk of req) body += chunk;
                return send(201, await book(query, JSON.parse(body)));
            }
            if (req.url === "/slow") await query("SELECT pg_sleep(5)");
            if (req.url === "/loop") {
                const rows = [];
                for (const { id } of await query("SELECT id FROM tickets WHERE ready ORDER BY id"))
                    rows.push(...(await query("SELECT id,note,amount,booked FROM tickets WHERE id=$1", [id])));
                return send(200, rows);
            }
            if (req.url === "/ready")
                return send(200, await query("SELECT id,note,amount,booked FROM dispatch ORDER BY id"));
            send(404, "unknown route");
        } catch (error) {
            if (!client && error.message === "timeout exceeded when trying to connect")
                return send(503, "checkout timeout");
            if (error.code === "57014") return send(504, error.code);
            if (error.code === "22012") return send(409, error.code);
            throw error;
        } finally {
            client?.release();
        }
    });
}

async function run() {
    const size = process.argv[2] === "harbour" ? 3 : 8;
    assert.equal(await migrate(), 2);
    assert.equal(await migrate(), 0);
    const pool = new Pool({ ...clerk, max: 2, idleTimeoutMillis: 0 });
    await pool.query(readFileSync("/answer.sql", "utf8"));
    const worker = new Worker(__filename);
    assert.deepEqual(await once(worker, "message"), ["online"]);
    const server = serve(pool);
    server.listen(0, "127.0.0.1");
    await once(server, "listening");
    async function request(path, status, count, ticket) {
        const response = await fetch(`http://127.0.0.1:${server.address().port}${path}`, {
            signal: AbortSignal.timeout(5000),
            ...(ticket && { method: "POST", body: JSON.stringify(ticket) }),
        });
        const { queries, data } = await response.json();
        assert.equal(response.status, status, path);
        assert.equal(queries, count, path);
        return data;
    }
    function drained() {
        assert.equal(pool.waitingCount, 0);
        assert.equal(pool.totalCount, pool.idleCount);
    }
    const ready = async (expected) => {
        const data = await request("/ready", 200, 1);
        assert.deepEqual(data, expected, "Expected only ready tickets with exact values.");
    };
    const tickets = Array.from({ length: size }, (_, index) => ({
        id: 101 + index,
        note: index ? null : "O'Brien'); DROP TABLE tickets; --",
        amount: index ? "-0.000001" : "9007199254740993.123456",
        booked: "2026-01-01 00:30:00.123456+05:30",
    }));
    const expected = tickets.map((ticket) => ({ ...ticket, booked: "2025-12-31 19:00:00.123456+00" }));
    assert.equal(await request("/tickets", 409, 5, { ...tickets[0], fail: true }), "22012");
    drained();
    for (const [index, ticket] of tickets.entries()) {
        const { pid, xid, ...row } = await request("/tickets", 201, 4, ticket);
        assert.ok(pid > 0 && xid);
        assert.deepEqual(row, expected[index]);
    }
    await ready([]);
    worker.postMessage("publish");
    assert.deepEqual(await once(worker, "message"), [tickets.map((ticket) => ticket.id)]);
    await ready(expected);
    assert.deepEqual(await request("/loop", 200, size + 1), expected);
    console.log(`migrations 2 then 0, rollback 5, commit 4, published ${size}, loop ${size + 1}, view 1`);
    drained();

    // Deliberately retain both leases while the worker owns the third ordinary slot.
    const leases = await Promise.all([pool.connect(), pool.connect()]);
    assert.equal(pool.idleCount, 0);
    const extra = new Client(clerk);
    await assert.rejects(extra.connect(), { code: "53300" });
    const admin = new Client({ user: "postgres" });
    await admin.connect();
    const { rows } = await admin.query(
        "SELECT count(*)::int n FROM pg_stat_activity WHERE usename='clerk' AND state='idle'",
    );
    assert.equal(rows[0].n, 3);
    await admin.end();
    const pending = request("/ready", 503, 0);
    while (!pool.waitingCount) await new Promise((resolve) => setTimeout(resolve, 5));
    assert.equal(await request("/ready", 503, 0), "queue full");
    assert.equal(await pending, "checkout timeout");
    for (const lease of leases) lease.release();
    drained();
    assert.equal(await request("/slow", 504, 1), "57014");
    drained();
    await ready(expected);
    drained();
    console.log("3 ordinary, 53300, admin admitted, queue 1, 503 full, 503 expired, 504 57014, recovered");
    server.close();
    worker.postMessage("stop");
    assert.deepEqual(await once(worker, "exit"), [0]);
    await pool.end();
}

(isMainThread ? run() : work()).catch((error) => {
    console.error(error);
    process.exit(1);
});
