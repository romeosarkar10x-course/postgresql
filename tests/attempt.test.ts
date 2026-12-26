import assert from "node:assert/strict";
import { test } from "node:test";
import { loadCourse } from "../server/course.ts";
import { attemptRecord, conceptRecord, type Attempt } from "../shared/attempt.ts";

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

test("all concept fixtures retain exact selections and ungraded reasoning without exposing answer keys", () => {
    const concepts = loadCourse().filter((q) => q.mode === "decision" || q.mode === "matching");
    assert.equal(concepts.length, 136);
    for (const q of concepts) {
        const matching = q.mode === "matching";
        const correct: string[] = matching ? JSON.parse(q.solution) : [q.solution];
        const wrong = matching ? [...correct.slice(1), correct[0]!] : [Object.keys(q.corrections!)[0]!];
        const record = conceptRecord(
            q,
            {
                ...attempt,
                before: "Changed requirement",
                submissions: [wrong, correct].map((choices, i) => ({
                    sql: matching ? JSON.stringify(choices) : choices[0]!,
                    at: attempt.startedAt,
                    outcome: i ? "passed" : "failed",
                    reasoning: i ? "Alternative explanation" : "password=LEAK",
                })),
            },
            { ...notes, explanation: "token=LEAK" },
        );
        assert.deepEqual(
            record.submissions.map((s) => s.answers),
            [wrong, correct],
            q.id,
        );
        assert.equal(record.submissions[1]?.reasoning, "Alternative explanation");
        assert.equal(record.recognition, "passed");
        assert(record.missing.includes("answers or reasoning at check"));
        assert(record.missing.includes("explanation"));
        assert(!JSON.stringify(record).includes("LEAK"));
        assert(!("solution" in record.fixture || "review" in record.fixture || "corrections" in record.fixture));
        assert(!("outcome" in record));
    }
});
