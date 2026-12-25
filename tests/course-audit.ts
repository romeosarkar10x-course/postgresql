import { writeFileSync } from "node:fs";
import { loadCourse } from "../server/course.ts";
import { readProgram } from "../server/programs.ts";
import type { Quest } from "../shared/contracts.ts";
import { rehearsals } from "../shared/rehearsals.ts";

// Reviewed against the specific counterexamples in tests/smoke.ts. A generic
// rejection (e.g. an unrelated routine) is weaker than a task-specific probe.
const targeted = new Set([
    "storage-policy",
    "tag-containment",
    "slug-cleanup",
    "stage-order",
    "reset-counters",
    "fk-index-audit",
    "anonymous-orders",
    "unpaid-customers",
    "capture-gaps",
    "safe-ratios",
    "march-boundary",
    "latest-capture",
    "repeat-buyers",
    "daily-gaps",
    "running-balance",
    "reconcile-lines",
    "repair-line-credit",
    "meter-rollover",
    "port-plan-order",
    "port-sold-minus-held",
    "port-course-leader",
    "port-return-network",
    "port-crate-fractions",
    "research-observations",
    "telemetry-deltas",
    "specimen-snapshot",
    "journal-access",
    "flight-connection",
    "library-amnesty",
    "busy-dispatch",
    "snapshot-ledger",
    "single-settler",
    "restore-serial",
    "east-policy",
    "shift-swap",
    "ordered-receipts",
    "joint-frequencies",
    "freight-brackets",
    "harbor-alert",
    "statement-summary",
    "transfer-boundary",
    "private-margin",
    "restock-transfer",
    "debt-receipts",
    "replay-credit",
    "stock-floor",
    "bin-design",
    "stock-import",
]);

function sqlGap(q: Quest) {
    if (q.id === "stock-floor") return "Review transfer to fresh data";
    if (
        targeted.has(q.id) ||
        q.difficulty === "Debug" ||
        (q.area === "Mixed" && q.difficulty === "Transfer" && q.starter)
    )
        return "Check an alternative solution";
    return "Check a plausible wrong answer";
}

function assessment(q: Quest): [string, string, string] {
    switch (q.mode) {
        case "result":
            return [
                q.requiresPlan ? "server/grading.ts" : "server/database.ts",
                q.dataset +
                    " visible and hidden columns and row multiplicities" +
                    (q.ordered ? " in order" : "") +
                    (q.requiresPlan ? " plus matching plan capture and note length" : ""),
                sqlGap(q),
            ];
        case "program":
            return [
                "content/programs/" + q.id + ".json5",
                readProgram("content", q.id)
                    .checks.map((c) => c.label)
                    .join(" | "),
                sqlGap(q),
            ];
        case "change": {
            const probes: Record<string, string> = {
                "stock-floor": "Repaired rows, validated constraint and accepted and rejected inserts",
                "bin-design": "Catalog shape, key, duplicate, null and nonpositive slot probes",
                "stock-import": "Exact inventory and staging after each of two imports",
            };
            return [
                "server/changes.ts",
                probes[q.id] ??
                    "Stock and staging on two inventories" +
                        (/\bRETURNING\b/i.test(q.solution) ? " plus returned columns and rows" : "") +
                        (q.id === "replay-credit" ? " after replay" : ""),
                sqlGap(q),
            ];
        }
        case "investigation":
            return [
                "server/grading.ts",
                q.evidence.length +
                    " statement patterns, " +
                    q.evidenceSequence.length +
                    " ordered steps, note length and " +
                    (q.id === "two-counts" ? "six observed counts matched to report" : "keyed conclusion"),
                q.id === "two-counts" ? "Review explanation" : "Verify observed outcome and explanation",
            ];
        case "decision":
            return ["server/app.ts", "Keyed choice and both distractors", "Review reasoning or test performance"];
        case "matching":
            return ["server/app.ts", "Exact assignment and rotated mismatch", "Test application on a new case"];
        case "lab":
            return [
                "lab-manager/manager.mjs",
                "17 to 18 schema, keys, constraints, indexes, sequences and row comparison on guided and changed fixtures",
                "Review independent cutover and rollback",
            ];
    }
}

// The first column of each pair is the brief. The second describes the
// automated boundary, which can be narrower than the project review sheet.
const projects = {
    bank: [
        "Serialize idempotent transfers and prevent overdrafts",
        "Contended replay, 23514, competing debits, per-token and account reconciliation",
    ],
    tickets: [
        "Reserve seats under contention and expire holds",
        "Winner at initial and renewal races, expiry and second seat",
    ],
    analytics: ["Report cohorts and rolling sales", "Exact monthly and daily rows after duplicates and a calendar gap"],
    tenants: [
        "Isolate tenant data and audit writes",
        "Two logins, cross-tenant write denials, audit access and actor checks after schema change",
    ],
    events: [
        "Partition, deduplicate and expire events",
        "Row totals, partition identities, rollback and retained event",
    ],
    incident: [
        "Diagnose blocking and tune dispatch without losing data",
        "Blocker observed, unchanged rows and restored report at two scales. Plans printed only",
    ],
} as const;

const terminal = {
    backfill: [
        "Backfill around a concurrent writer",
        "Only unlocked ID returned and both labels preserved after rollback",
    ],
    contention: ["Claim work and handle concurrent failures", "40P01, 40001, one claim and one clerk on duty"],
    operations: [
        "Enforce tenant isolation and promote a replica",
        "42501, snapshot, connection limit, replay catch-up and promoted total",
    ],
    rescue: ["Recover a deleted receipt selectively", "Restore totals and exact live rows after two repairs"],
    programs: [
        "Calculate fees, transfer cash and audit changes",
        "Boundary values, privileges, exceptions, rollback, balances and audit rows",
    ],
    move: [
        "Compare transfers and move a selected schema",
        "Serial and parallel reconciliation plus selective restore dependencies and permissions",
    ],
    transfer: [
        "Recover an interrupted restore and reverse cutover",
        "Permission and COPY failures, retry, conflict rollback and acknowledged writes",
    ],
    benchmark: [
        "Measure lookup and report performance before and after indexing",
        "Identical results and latency sample counts. No speed threshold",
    ],
    recovery: [
        "Reconcile receipts after crash and named-point recovery",
        "Exact survivor IDs after restart and promotion",
    ],
} as const;

const tours = {
    nodeLimit: ["Trace ExecLimit stopping requests", "Predict fourth request at LIMIT_WINDOWEND"],
    nodeSeqscan: ["Trace ExecSeqScan to SeqNext", "Compare scan rows and debugger stack frames"],
    nodeSort: ["Trace blocking input in ExecSort", "Compare top-N input and index transfer plans"],
} as const;

export function inventory() {
    const rows = loadCourse().map((q) => {
        const [grader, check, gap] = assessment(q);
        return [
            q.id,
            q.mode,
            q.title + " — " + (q.prompts?.join(" | ") ?? q.task),
            q.mode === "lab" ? "tests/migration.ts" : "tests/smoke.ts",
            grader,
            check,
            "reference",
            gap,
        ];
    });
    for (const [id, r] of Object.entries(rehearsals))
        rows.push([
            id,
            "rehearsal",
            r.title + " — " + r.invariant,
            "tests/rehearsals.ts",
            "fieldwork/" + id + ".sh",
            "Script assertions, manager output checkpoints, changed row count, cleanup and evidence download",
            "scripted",
            "Review independent diagnosis",
        ]);
    for (const [id, [goal, check]] of Object.entries(projects))
        rows.push([
            id,
            "project",
            goal,
            "fieldwork/projects/submit.sh",
            "fieldwork/projects/assess.sh",
            check,
            "grader-only",
            "Collect both submissions and review sheet",
        ]);
    for (const [id, [goal, check]] of Object.entries(terminal))
        rows.push([
            id,
            "terminal",
            goal,
            ["benchmark", "recovery"].includes(id) ? "compose.yaml" : "fieldwork/run.sh",
            "fieldwork/" + (id === "programs" ? "programs/check" : id) + ".sh",
            check,
            "scripted",
            "Assess independent execution",
        ]);
    for (const [id, [goal, check]] of Object.entries(tours))
        rows.push([
            id,
            "source",
            goal,
            "fieldwork/executor.md",
            "README.md",
            check,
            "guided",
            "Review trace, diagnostic counter and regression",
        ]);
    return rows;
}

export function render() {
    return (
        [
            ["id", "kind", "objective", "runner", "check_source", "strongest_check", "evidence", "next_review"],
            ...inventory(),
        ]
            .map((row) => row.map((value) => value.replace(/\s+/g, " ").trim()).join("\t"))
            .join("\n") + "\n"
    );
}

if (import.meta.main) writeFileSync("audit/course.tsv", render());
