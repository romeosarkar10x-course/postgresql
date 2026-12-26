const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { Socket } = require("node:net");
const { setTimeout: sleep } = require("node:timers/promises");
const { Client, DatabaseError } = require("pg");

const clerk = { user: "clerk", statement_timeout: 2000 };
const observer = new Client(clerk);

// Swallow the reply below pg's parser, even if the frame spans multiple reads.
class LossySocket extends Socket {
    push(chunk, encoding) {
        if (!this.suppressReply || !chunk) return super.push(chunk, encoding);
        this.reply = Buffer.concat([this.reply, chunk]);
        if (this.reply.length >= 12) this.destroy();
        return true;
    }
}

async function attempt(id, units, collide, lose, revisions) {
    const stream = new LossySocket();
    const client = new Client({ ...clerk, stream });
    let disconnected;
    client.on("error", (error) => {
        disconnected = error;
    });
    await client.connect();
    try {
        await client.query("BEGIN ISOLATION LEVEL REPEATABLE READ");
        const {
            rows: [stock],
        } = await client.query("SELECT * FROM stock");
        revisions.push(stock.revision);
        const {
            rows: [row],
        } = await client.query("SELECT claim($1,$2) AS decision", [id, units]);
        assert.ok(["new", "repeat", "conflict"].includes(row.decision), "Expected a claim decision.");
        if (row.decision === "new") {
            if (collide) await observer.query("UPDATE stock SET revision=revision+1");
            await client.query("UPDATE stock SET remaining=$1", [stock.remaining - units]);
        }
        if (lose) {
            stream.reply = Buffer.alloc(0);
            stream.suppressReply = true;
        }
        try {
            await client.query("COMMIT");
            return row.decision;
        } catch (error) {
            if (error instanceof DatabaseError) throw error;
            // Only the fault injector sees the CommandComplete frame.
            assert.equal(error, disconnected);
            assert.equal(stream.reply.subarray(0, 12).toString("hex"), "430000000b434f4d4d495400");
            return "unknown";
        }
    } catch (error) {
        await client.query("ROLLBACK");
        throw error;
    } finally {
        await client.end();
    }
}

async function request(id, units, { collisions = 0, lose = false, random = Math.random } = {}) {
    const trace = { outcomes: [], revisions: [], waits: [] };
    for (let index = 0; index < 3; index++) {
        try {
            trace.outcomes.push(await attempt(id, units, index < collisions, lose, trace.revisions));
            break;
        } catch (error) {
            if (!(error instanceof DatabaseError)) throw error;
            trace.outcomes.push(error.code);
            if (error.code !== "40001" || index === 2) break;
            const base = 10 * 2 ** index;
            const delay = base + Math.floor(random() * base);
            trace.waits.push(delay);
            await sleep(delay);
        }
    }
    console.log(
        id,
        trace.outcomes.join(" -> "),
        "revisions",
        trace.revisions.join(","),
        "wait ms",
        trace.waits.join(",") || "none",
    );
    return trace;
}

async function main() {
    const site = process.argv[2];
    const units = Number(process.argv[3]);
    const lost = site + "-lost";
    const retry = site + "-retry";
    await observer.connect();
    await observer.query(`
        CREATE TABLE receipts(id text PRIMARY KEY, units int NOT NULL CHECK (units > 0));
        CREATE TABLE stock(remaining int NOT NULL CHECK (remaining >= 0), revision int NOT NULL);
        INSERT INTO stock VALUES (100,0)`);
    await observer.query(readFileSync("/answer.sql", "utf8"));

    async function reconcile(expected, remaining, revision) {
        const { rows } = await observer.query("SELECT id,units FROM receipts ORDER BY id");
        assert.deepEqual(rows, expected, "Expected immutable receipts.");
        const stock = await observer.query("SELECT * FROM stock");
        assert.deepEqual(stock.rows, [{ remaining, revision }], "Expected one debit per key.");
        console.log(
            "receipts",
            rows.map((row) => row.id + "=" + row.units).join(","),
            "remaining",
            remaining,
            "revision",
            revision,
        );
    }

    const first = [{ id: lost, units }];
    const balance = 100 - units;
    assert.deepEqual(await request(lost, units, { lose: true }), { outcomes: ["unknown"], revisions: [0], waits: [] });
    await reconcile(first, balance, 0);
    assert.deepEqual((await request(lost, units)).outcomes, ["repeat"], "Expected replay.");
    await reconcile(first, balance, 0);
    assert.deepEqual((await request(lost, units + 1)).outcomes, ["conflict"], "Expected payload conflict.");
    await reconcile(first, balance, 0);

    // A rejected debit must roll back the receipt inserted earlier in the transaction.
    assert.deepEqual(await request(retry, 101), { outcomes: ["23514"], revisions: [0], waits: [] });
    await reconcile(first, balance, 0);
    const draws = [0.25, 0.75, 0.5, 0];
    const random = () => draws.shift();
    assert.deepEqual(await request(retry, 2, { collisions: 3, random }), {
        outcomes: ["40001", "40001", "40001"],
        revisions: [0, 1, 2],
        waits: [12, 35],
    });
    await reconcile(first, balance, 3);
    assert.deepEqual(await request(retry, 2, { collisions: 2, random }), {
        outcomes: ["40001", "40001", "new"],
        revisions: [3, 4, 5],
        waits: [15, 20],
    });
    await reconcile([...first, { id: retry, units: 2 }], balance - 2, 5);
}

main()
    .finally(() => observer.end())
    .catch((error) => {
        console.error(error);
        process.exitCode = 1;
    });
