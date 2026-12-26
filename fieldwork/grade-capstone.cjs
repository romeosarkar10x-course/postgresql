const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { Client } = require("pg");

// Recompute from individual client observations, ignoring the application's summary values.
function reconcile(events, rows, release, seed) {
    const select = (event) => events.filter((e) => e.event === event);
    const one = (event, name) => {
        const matches = select(event).filter((e) => !name || (e.name ?? e.label) === name);
        assert.equal(matches.length, 1, event + " " + (name ?? ""));
        return matches[0];
    };
    assert.equal(one("run").release, release);
    assert.equal(one("run").seed, seed);
    const requests = new Map();
    const denied = new Map();
    for (const e of events) {
        if (e.event === "request") {
            assert.equal(e.ticket, 2000001 + requests.size, "Request sequence");
            requests.set(e.ticket, { ...e });
        } else if (e.event === "ack" || e.event === "denied") {
            const request = requests.get(e.ticket);
            assert(request && request.end === undefined, "Unknown or already acknowledged ticket " + e.ticket);
            if (e.event === "ack") {
                assert(e.end >= request.start && e.end <= e.ms, "Invalid acknowledgment time");
                request.end = e.end;
            } else {
                assert.equal(e.id, request.id);
                assert.equal(e.code, "42501");
                denied.set(e.id, request);
            }
        }
    }
    const all = [...requests.values()];
    assert(
        all.every((r) => r.end !== undefined),
        "Unacknowledged request",
    );
    assert.equal(one("drained").requests, all.length);
    const missing = new Map(requests);
    for (const row of rows) {
        const request = missing.get(row.ticket);
        assert(request, "Duplicate or invented ticket " + row.ticket);
        const { ticket, gate, fare, channel } = request;
        assert.deepEqual(row, { ticket, gate, fare, channel }, "Altered ticket " + ticket);
        missing.delete(ticket);
    }
    assert.equal(missing.size, 0, "Lost receipts: " + missing.size + ", first " + missing.keys().next().value);

    const p95 = {};
    for (const label of ["baseline", "fixed", "legacy"]) {
        const { times } = one("lookup", label);
        assert(times.length === 12 && times.every((n) => Number.isFinite(n) && n >= 0));
        p95[label] = Math.max(...times);
        if (label !== "baseline") assert(p95[label] < Math.min(50, p95.baseline / 2), label + " lookup budget");
    }
    const rates = {};
    for (const name of ["baseline", "mixed", "recovered", "legacy"]) {
        const { start, end } = one("writes", name);
        assert(start >= one("phase", name).ms && end - start >= 350, "Short window");
        const batch = all.filter((r) => r.phase === name && r.start > start && r.end <= end);
        rates[name] = (1000 * batch.length) / (end - start);
        assert(rates[name] >= 30, name + " throughput");
        for (const id of [0, 1, 2]) {
            const channel = id && ["mixed", "recovered"].includes(name) ? "app" : "desk";
            const writes = batch.filter((r) => r.id === id);
            assert(writes.length && writes.every((r) => r.channel === channel), name + " routing");
        }
    }
    const { start } = one("recovery");
    assert(start >= one("phase", "outage").ms);
    const downtime = Math.max(
        ...[0, 1, 2].map((id) => {
            const r = denied.get(id);
            assert(r && r.end >= start, "Missing outage retry");
            return r.end - start;
        }),
    );
    assert(downtime <= 3000, "Downtime budget");
    return { receipts: all.length, lost: 0, duplicates: 0, p95, rates, downtime };
}

async function probe(client) {
    const query = async (sql) => (await client.query(sql)).rows;
    const tables = await query(`
        select relname, relpersistence, pg_get_userbyid(relowner) as owner
        from pg_class where oid in ('public.taps'::regclass,'public.rollout'::regclass)
        and relkind='r' order by relname`);
    assert.deepEqual(
        tables,
        ["rollout", "taps"].map((relname) => ({ relname, relpersistence: "p", owner: "deploy" })),
        "Logged tables",
    );
    const grants = await query(`
        select relname, privilege_type, is_grantable, grantee='scanner'::regrole as scanner
        from pg_class c cross join lateral aclexplode(c.relacl)
        where c.oid in ('public.taps'::regclass,'public.rollout'::regclass) and grantee <> relowner
        order by relname, privilege_type`);
    assert.deepEqual(
        grants,
        [
            ["rollout", "SELECT"],
            ["taps", "INSERT"],
            ["taps", "SELECT"],
        ].map(([relname, privilege_type]) => ({ relname, privilege_type, is_grantable: false, scanner: true })),
        "Table grants",
    );
    assert.deepEqual(
        await query(`
        select attname from pg_attribute where attrelid in ('public.taps'::regclass,'public.rollout'::regclass)
        and attacl is not null`),
        [],
        "Column grants",
    );
    await client.query("begin; set local role scanner");
    try {
        assert.deepEqual(await query("select mobile from public.rollout"), [{ mobile: false }], "Rollback flag");
        const ticket = 2147483646;
        await client.query(`insert into public.taps(ticket,gate,fare) values (${ticket},1,1)`);
        await client.query(`insert into public.taps(ticket,gate,fare,channel) values (${ticket + 1},10000,500,'app')`);
        assert.deepEqual(
            await query(`select channel from public.taps where ticket>=${ticket} order by ticket`),
            [{ channel: "desk" }, { channel: "app" }],
            "Post-crash client compatibility",
        );
        for (const [values, code] of [
            [`${ticket},1,1,'app'`, "23505"],
            ["null,1,1,'desk'", "23502"],
            ["0,null,1,'desk'", "23502"],
            ["0,1,null,'desk'", "23502"],
            ["0,1,1,null", "23502"],
            ["0,0,1,'desk'", "23514"],
            ["0,10001,1,'desk'", "23514"],
            ["0,1,0,'desk'", "23514"],
            ["0,1,501,'desk'", "23514"],
            ["0,1,1,'web'", "23514"],
        ]) {
            await client.query("savepoint invalid");
            await assert.rejects(
                client.query(`insert into public.taps(ticket,gate,fare,channel) values (${values})`),
                { code },
                "Constraint probe " + values,
            );
            await client.query("rollback to invalid");
        }
    } finally {
        await client.query("rollback");
    }
}

async function grade(path, release, seed) {
    const events = readFileSync(path, "utf8").trim().split("\n").map(JSON.parse);
    const client = new Client();
    await client.connect();
    try {
        const {
            rows: [history],
        } = await client.query(
            `
            select count(*)::int as total, count(distinct ticket)::int as unique,
                count(*) filter (where ticket between 1 and 2000000 and gate=1+(ticket*37+$1)%10000
                    and fare=1+(ticket*19+$1)%500 and channel='desk')::int as correct
            from public.taps where ticket<=2000000 or ticket is null`,
            [seed],
        );
        assert.deepEqual(history, { total: 2000000, unique: 2000000, correct: 2000000 }, "Historical receipts");
        const { rows } = await client.query(
            "select ticket,gate,fare,channel from public.taps where ticket>2000000 order by ticket",
        );
        console.log("Recovered taps (ticket|gate|fare|channel)");
        for (const row of rows) console.log(Object.values(row).join("|"));
        const metrics = reconcile(events, rows, release, seed);
        await probe(client);
        console.log(
            JSON.stringify({ event: "grade", history, ...metrics, grants: true, constraints: true, rollback: true }),
        );
    } finally {
        await client.end();
    }
}
module.exports = { grade, reconcile };
