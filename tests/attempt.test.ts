import assert from "node:assert/strict";
import { test } from "node:test";
import { attemptRecord, type Attempt } from "../shared/attempt.ts";

const attempt: Attempt = {
    context: { version: null, cursor: 10, scale: null },
    startedAt: "2026-12-25T00:00:00.000Z",
    prediction: "one row",
    before: "",
    assistanceSeen: true,
    submissions: [],
    rebuilds: [],
};
const notes = { after: "", explanation: "", assistance: "", cleanup: "" };
test("attempts identify missing evidence and withhold credentials, samples and full plans", () => {
    const record = attemptRecord(
        { id: "sample", mode: "investigation", dataset: "market" },
        attempt,
        [
            {
                session: "A",
                action: "explain",
                at: attempt.startedAt,
                sql: "SELECT 'postgres://admin:LEAK@db/app'",
                columns: ["LEAK"],
                rows: [["LEAK"]],
                elapsed_ms: 2,
                plan: { Plan: { "Node Type": "Result", "Actual Rows": 1, Filter: "LEAK" } },
            },
        ],
        { ...notes, explanation: "API_KEY=LEAK", cleanup: "SET password = 'LEAK'" },
    );
    assert(!JSON.stringify(record).includes("LEAK"));
    assert.equal(record.runs[0]?.planRows, 1);
    assert.deepEqual(record.missing, [
        "postgresql",
        "startingScale",
        "before",
        "after",
        "explanation",
        "assistance",
        "cleanup",
        "outcome",
        "commands",
    ]);
    assert.equal(record.hintOrSolutionFlagSeen, true);
});
test("a failed retry replaces the latest outcome, preserving earlier submissions", () => {
    const record = attemptRecord(
        { id: "sample", mode: "change", dataset: "stock" },
        {
            ...attempt,
            submissions: [
                { sql: "UPDATE stock SET qty=1", at: attempt.startedAt, outcome: "passed" },
                { sql: "UPDATE stock SET qty=2", at: attempt.startedAt, outcome: "failed" },
            ],
        },
        [],
        notes,
    );
    assert.equal(record.seed, "db/stock/seed.sql");
    assert.equal(record.submissions.length, 2);
    assert.equal(record.outcome, "failed");
    assert.equal(record.graderCleanup, undefined);
});
