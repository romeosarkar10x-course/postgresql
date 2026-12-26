const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { reconcile } = require("../fieldwork/grade-capstone.cjs");
const lines = readFileSync(process.argv[2], "utf8").split("\n");
const events = lines.filter((line) => line.startsWith('{"event":')).map(JSON.parse);
const rows = lines
    .filter((line) => /^\d+\|/.test(line))
    .map((line) => {
        const [ticket, gate, fare, channel] = line.split("|");
        return { ticket: +ticket, gate: +gate, fare: +fare, channel };
    });
const { release, seed } = events[0];
function reject(change, reason) {
    const copy = structuredClone({ events, rows });
    change(copy.events, copy.rows);
    assert.throws(() => reconcile(copy.events, copy.rows, release, seed), reason);
}
reconcile(events, rows, release, seed);
reject((_, r) => r.push(r[0]), /Duplicate or invented/);
reject((_, r) => r.push({ ...r[0], ticket: 0 }), /Duplicate or invented/);
reject((_, r) => r.pop(), /Lost receipts/);
reject((_, r) => r[0].fare++, /Altered ticket/);
reject((e) => e.push(e.find((x) => x.event === "ack")), /already acknowledged/);
reject(
    (e) =>
        e.splice(
            e.findIndex((x) => x.event === "ack"),
            1,
        ),
    /Unacknowledged/,
);
reject((e) => (e.find((x) => x.label === "legacy" && x.times).times[0] = 50), /lookup budget/);
reject((e) => (e.find((x) => x.event === "writes").end += 100000), /throughput/);
reject((e) => {
    const denied = e.find((x) => x.event === "denied");
    const ack = e.find((x) => x.event === "ack" && x.ticket === denied.ticket);
    ack.ms = ack.end = e.find((x) => x.event === "recovery").start + 3001;
}, /Downtime/);
