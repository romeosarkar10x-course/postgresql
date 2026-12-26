const assert = require("node:assert/strict");
const { readFileSync, appendFileSync } = require("node:fs");
const { setTimeout: sleep } = require("node:timers/promises");
const { Client } = require("pg");

const release = process.argv[2];
const seed = Number(process.argv[3]);
const epoch = performance.now();
const now = () => Math.round(performance.now() - epoch);
const ledger = process.argv[4];
const log = (event, data) => {
    const line = JSON.stringify({ event, ms: now(), ...data });
    appendFileSync(ledger, line + "\n");
    console.log(line);
};
const sections = readFileSync("/answer.sql", "utf8")
    .trim()
    .split(/^-- (fix|migrate|recover|rollback)\s*$/m);
assert.deepEqual(
    sections.filter((_, i) => i % 2),
    ["fix", "migrate", "recover", "rollback"],
    "Expected four ordered sections",
);
assert.equal(sections[0], "");
const plan = new Map();
for (let i = 1; i < sections.length; i += 2) {
    assert(sections[i + 1].trim(), "Empty deployment step");
    plan.set(sections[i], sections[i + 1].trim());
}

async function connect(user) {
    const client = new Client({ user, statement_timeout: 10000, lock_timeout: 500 });
    await client.connect();
    return client;
}

let running = true;
let phase = "baseline";
let next = 2000000;
const commits = [];
const failures = [];
const period = 10 + (seed % 15);

// One outstanding ticket per terminal. Retry a denied write with the same payload.
async function terminal(id) {
    const client = await connect("scanner");
    try {
        while (running) {
            const mobile = id !== 0 && (await client.query("select mobile from rollout")).rows[0].mobile;
            if (!running) break;
            const ticket = ++next;
            const gate = 1 + ((ticket * 37 + seed) % 10000);
            const fare = 1 + ((ticket * 19 + seed) % 500);
            const request = { id, ticket, gate, fare, channel: mobile ? "app" : "desk", start: now() };
            log("request", { phase, ...request });
            while (running) {
                try {
                    if (mobile) {
                        await client.query("insert into taps(ticket,gate,fare,channel) values ($1,$2,$3,'app')", [
                            ticket,
                            gate,
                            fare,
                        ]);
                    } else {
                        await client.query("insert into taps(ticket,gate,fare) values ($1,$2,$3)", [
                            ticket,
                            gate,
                            fare,
                        ]);
                    }
                    commits.push({ ...request, phase, end: now() });
                    log("ack", { phase, ticket, end: commits.at(-1).end });
                    break;
                } catch (error) {
                    if (phase !== "outage" || error.code !== "42501") throw error;
                    failures.push(id);
                    log("denied", { id, ticket, code: error.code, message: error.message });
                    await sleep(25);
                }
            }
            await sleep(period);
        }
    } finally {
        await client.end();
    }
}

async function waitFor(test, label) {
    const deadline = now() + 3000;
    while (!test()) {
        assert(now() < deadline, label);
        await sleep(10);
    }
}

function stage(name) {
    phase = name;
    log("phase", { name });
}

async function deploy(name) {
    const client = await connect("deploy");
    try {
        log("deploy", { name, sql: plan.get(name) });
        await client.query(plan.get(name));
    } finally {
        await client.end();
    }
}

async function sample(reader, label) {
    const sql = "select ticket,fare from taps where gate=$1 and ticket<=2000000 order by fare desc,ticket desc limit 5";
    const times = [];
    for (let i = 0; i < 12; ++i) {
        const gate = 1 + ((seed + i * 97) % 10000);
        if (!i) {
            const result = await reader.query("explain (analyze,buffers,timing off) " + sql, [gate]);
            log("plan", { label, lines: result.rows.map((row) => row["QUERY PLAN"]) });
        }
        const start = performance.now();
        const { rows } = await reader.query(sql, [gate]);
        times.push(performance.now() - start);
        let ticket = 2000000;
        while (1 + ((ticket * 37 + seed) % 10000) !== gate) --ticket;
        assert.equal(rows.length, 5);
        for (const row of rows) {
            assert.deepEqual(row, { ticket, fare: 1 + ((ticket * 19 + seed) % 500) });
            ticket -= 10000;
        }
    }
    const p95 = Math.max(...times);
    log("lookup", { label, times, p95 });
    return p95;
}

async function traffic(name, mixed) {
    stage(name);
    const offset = commits.length;
    const start = now();
    while (now() - start < 350) await sleep(350 - (now() - start));
    const batch = commits.slice(offset).filter((row) => row.start > start);
    const end = now();
    const rate = (batch.length * 1000) / (end - start);
    log("writes", { name, start, end, count: batch.length, rate });
    assert(rate >= 30, "Throughput budget");
    for (const id of [0, 1, 2]) {
        const expected = mixed && id ? "app" : "desk";
        assert(
            batch.some((row) => row.id === id && row.channel === expected),
            name + " routing",
        );
    }
}

async function exercise() {
    const reader = await connect("scanner");
    const owner = await connect("deploy");
    try {
        await traffic("baseline", false);
        const baseline = await sample(reader, "baseline");
        stage("fix");
        await deploy("fix");
        const fixed = await sample(reader, "fixed");
        assert(fixed < baseline / 2 && fixed < 50, "Lookup budget");
        stage("migrate");
        await deploy("migrate");
        await traffic("mixed", true);
        stage("outage");
        const start = now();
        await owner.query("revoke insert on taps from scanner");
        await waitFor(() => new Set(failures).size === 3, "Outage did not reach every terminal");
        const offset = commits.length;
        await deploy("recover");
        await waitFor(() => new Set(commits.slice(offset).map((row) => row.id)).size === 3, "Recovery budget");
        log("recovery", { start, elapsed: now() - start });
        assert(now() - start <= 3000, "Recovery budget");
        await traffic("recovered", true);
        stage("rollback");
        await deploy("rollback");
        await traffic("legacy", false);
        const final = await sample(reader, "legacy");
        assert(final < baseline / 2 && final < 50, "Rollback lookup budget");
    } finally {
        await reader.end();
        await owner.end();
    }
}

async function main() {
    log("run", { release, seed, period });
    const workers = [0, 1, 2].map(terminal);
    try {
        await Promise.race([exercise(), ...workers]);
    } finally {
        running = false;
        await Promise.all(workers);
    }
    assert.equal(next - 2000000, commits.length, "Unacknowledged request at shutdown");
    log("drained", { requests: next - 2000000, acknowledged: commits.length });
}
const run = process.argv[5] === "grade" ? () => require("./grade-capstone.cjs").grade(ledger, release, seed) : main;
run().catch((error) => {
    console.error(error);
    process.exit(1);
});
