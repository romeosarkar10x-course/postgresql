const assert = require("node:assert/strict");
const { fork } = require("node:child_process");
const { once } = require("node:events");
const { readFileSync } = require("node:fs");
const { Client } = require("pg");

const connect = async () => {
    const db = new Client({ user: "clerk", statement_timeout: 2000 });
    await db.connect();
    return db;
};

async function claim(db, stage, event) {
    const { rows } = await db.query(
        `WITH next AS (
            SELECT id FROM jobs WHERE stage=$1 AND event=$2 AND state='ready'
              AND (deadline IS NULL OR deadline <= clock_timestamp())
            ORDER BY id LIMIT 1 FOR UPDATE SKIP LOCKED
        )
        UPDATE jobs j SET attempt=attempt+1,deadline=clock_timestamp()+interval '1 minute'
        FROM next WHERE j.id=next.id RETURNING j.*`,
        [stage, event],
    );
    return rows[0];
}

async function finish(db, job, state) {
    const { rowCount } = await db.query(
        `UPDATE jobs SET state=$3,deadline=NULL WHERE id=$1 AND attempt=$2
            AND state='ready' AND deadline > clock_timestamp()`,
        [job.id, job.attempt, state],
    );
    return rowCount;
}

async function worker(job, fault) {
    const db = await connect();
    await db.query("BEGIN");
    const live = await db.query(
        `SELECT id FROM jobs WHERE id=$1 AND attempt=$2
        AND state='ready' AND deadline > clock_timestamp() FOR UPDATE`,
        [job.id, job.attempt],
    );
    if (!live.rowCount) {
        await db.query("ROLLBACK");
        console.log("stale", job.stage, job.event, job.attempt);
        await db.end();
        return;
    }
    const payload = [job.event, job.units];
    if (job.stage === "publish") {
        await db.query("INSERT INTO jobs(stage,event,units) VALUES ('consume',$1,$2)", payload);
    } else if (job.units <= 0) {
        await db.query("ROLLBACK");
        const state = job.attempt >= 2 ? "dead" : "ready";
        assert.equal(await finish(db, job, state), 1);
        console.log("invalid units", job.event, job.attempt, state);
        await db.end();
        return;
    } else {
        await db.query("SELECT receive($1,$2)", payload);
    }
    if (fault === "before") process.kill(process.pid, "SIGKILL");
    await db.query("COMMIT");
    if (fault === "after") process.kill(process.pid, "SIGKILL");
    assert.equal(await finish(db, job, "done"), 1);
    console.log(job.stage, "acknowledged", job.event, job.attempt, "job", job.id);
    await db.end();
}

async function run(job, fault = "none") {
    const child = fork(__filename, [JSON.stringify(job), fault]);
    const result = await once(child, "exit");
    assert.deepEqual(result, fault === "none" ? [0, null] : [null, "SIGKILL"]);
    if (fault !== "none") console.log(job.stage, "SIGKILL", fault, "commit", job.event, job.attempt);
}

async function exercise(units) {
    const db = await connect();
    const rival = await connect();
    await db.query(`
        CREATE TABLE orders(event int PRIMARY KEY,units int NOT NULL);
        CREATE TABLE jobs(id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
            stage text NOT NULL,event int NOT NULL REFERENCES orders,units int NOT NULL,
            attempt int NOT NULL DEFAULT 0,deadline timestamptz,state text NOT NULL DEFAULT 'ready');
        CREATE TABLE receipts(event int PRIMARY KEY,units int NOT NULL);
        CREATE TABLE stock(units int NOT NULL);
        INSERT INTO stock VALUES (0);`);
    await db.query(readFileSync("/answer.sql", "utf8"));
    async function submit(end) {
        await db.query("BEGIN");
        await db.query("INSERT INTO orders VALUES (1,$1),(2,-1),(3,5)", [units]);
        await db.query("INSERT INTO jobs(stage,event,units) SELECT 'publish',event,units FROM orders ORDER BY event");
        await db.query(end);
    }
    await submit("ROLLBACK");
    assert.equal((await db.query("TABLE orders")).rowCount, 0);
    assert.equal((await db.query("TABLE jobs")).rowCount, 0);
    await submit("COMMIT");

    async function reconcile(expected) {
        assert.deepEqual(
            (await db.query("SELECT event,units FROM receipts ORDER BY event")).rows,
            expected,
            "Expected exact receipts.",
        );
        const total = expected.reduce((sum, row) => sum + row.units, 0);
        assert.deepEqual((await db.query("TABLE stock")).rows, [{ units: total }], "Expected one credit per event.");
        console.log("credited", expected.map((row) => row.event).join(",") || "none", "stock", total);
    }

    // Move only the chosen deadline into the past, leaving its generation intact.
    async function reclaim(job) {
        assert.equal(await claim(rival, job.stage, job.event), undefined);
        const expired = await db.query(
            `UPDATE jobs SET deadline=clock_timestamp()-interval '1 second'
             WHERE id=$1 AND attempt=$2 AND state='ready' AND deadline > clock_timestamp()`,
            [job.id, job.attempt],
        );
        assert.equal(expired.rowCount, 1);
        assert.equal(await finish(db, job, "done"), 0);
        const next = await claim(rival, job.stage, job.event);
        assert.equal(next.id, job.id);
        assert.equal(next.attempt, job.attempt + 1);
        assert.equal(await finish(db, job, "done"), 0);
        console.log(job.stage, "reclaimed job", job.id, "attempt", next.attempt);
        return next;
    }

    const first = [{ event: 1, units }];
    for (const stage of ["publish", "consume"]) {
        await db.query("BEGIN");
        let job = await claim(db, stage, 1);
        const other = await claim(rival, stage, 1);
        if (stage === "publish") assert.equal(other, undefined);
        else assert.ok(other.id > job.id);
        await db.query("COMMIT");
        console.log(stage, "rival", other ? "claimed duplicate" : "skipped lock");
        for (const fault of ["before", "after"]) {
            await run(job, fault);
            const committed = fault === "after";
            assert.equal(
                (await db.query("SELECT id FROM jobs WHERE stage='consume'")).rowCount,
                stage === "consume" ? 2 : Number(committed),
            );
            await reconcile(stage === "consume" && committed ? first : []);
            job = await reclaim(job);
        }
        await run(job);
        if (other) {
            await reconcile(first);
            await run(other);
            await reconcile(first);
        }
    }
    for (const event of [2, 3]) await run(await claim(db, "publish", event));
    for (let i = 0; i < 2; i++) await run(await claim(db, "consume", 2));
    assert.equal(await claim(db, "consume", 2), undefined);
    await reconcile(first);
    const old = await claim(db, "consume", 3);
    const current = await reclaim(old);
    await run(old);
    await reconcile(first);
    await run(current);
    await reconcile([...first, { event: 3, units: 5 }]);
    await db.end();
    await rival.end();
}

const [, , input, fault] = process.argv;
(fault ? worker(JSON.parse(input), fault) : exercise(Number(input))).catch((error) => {
    console.error(error);
    process.exit(1);
});
