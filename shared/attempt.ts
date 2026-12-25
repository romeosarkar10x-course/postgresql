import { z } from "zod";
import { type historySchema, type Quest, scaleSchema } from "./contracts.ts";

export const attemptContext = z.object({
    version: z.string().nullable(),
    scale: scaleSchema.nullable(),
    cursor: z.number().int().nonnegative(),
});

export type Submission = {
    sql: string;
    outcome: "passed" | "failed" | "unknown";
    at: string;
};
export type Attempt = {
    context: z.infer<typeof attemptContext>;
    startedAt: string;
    prediction: string;
    before: string;
    assistanceSeen: boolean;
    submissions: Submission[];
    rebuilds: { at: string; scale: string }[];
};

// Withhold the whole field so a multi-line secret or URI cannot leave a partial value.
function clean(text: string) {
    if (!text.trim()) return null;
    return /password|passwd|pgpass|secret|token|api[_ -]?key|private key|bearer\s|authorization|:\/\/|\b(?:sk|ghp)[_-][\w-]+|\b[\da-f]{32,}\b/i.test(
        text,
    )
        ? "[withheld]"
        : text.trim();
}

export function attemptRecord(
    q: Pick<Quest, "id" | "mode" | "dataset">,
    attempt: Attempt,
    history: z.infer<typeof historySchema>,
    notes: { after: string; explanation: string; assistance: string; cleanup: string },
) {
    const { context, startedAt, prediction, before, submissions, rebuilds, assistanceSeen } = attempt;
    const program = q.mode === "program";
    const dir = q.dataset === "market" ? "db" : "db/" + q.dataset;
    const last = submissions.at(-1);
    const record = {
        format: "night-market-attempt-v1",
        review: "Unverified learner record. Automatic checks do not establish independent completion.",
        exercise: q.id,
        mode: q.mode,
        startedAt,
        exportedAt: new Date().toISOString(),
        postgresql: context.version,
        fixture: program ? q.id : q.dataset,
        seed: program ? "content/programs/" + q.id + ".json5" : dir + "/seed.sql",
        startingScale: program ? "fresh database per submission" : context.scale,
        scaleScript:
            !program && (context.scale === "large" || rebuilds.some((r) => r.scale === "large"))
                ? dir + "/scale.sql"
                : undefined,
        rebuilds,
        prediction: clean(prediction),
        before: clean(before),
        after: clean(notes.after),
        explanation: clean(notes.explanation),
        assistance: clean(notes.assistance),
        hintOrSolutionFlagSeen: assistanceSeen,
        cleanup: clean(notes.cleanup),
        graderCleanup:
            last?.outcome === "passed" && (program || q.mode === "change")
                ? program
                    ? "Temporary database and role dropped"
                    : "Temporary schema and role dropped"
                : undefined,
        outcome: last?.outcome ?? null,
        submissions: submissions.map(({ sql, at, outcome }) => ({ at, sql: clean(sql), outcome })),
        runs: history
            .slice()
            .reverse()
            .map(({ at, session, action, sql, error, affectedRows, plan, rows }) => ({
                at,
                session,
                action,
                sql: clean(sql),
                sqlstate: error && /^[A-Z0-9]{5}$/.test(error) ? error : undefined,
                affectedRows,
                sampledRows: rows.length,
                planRows: plan?.Plan["Actual Rows"],
                executionMs: plan?.["Execution Time"],
            })),
        scope: program
            ? "Submissions in this view."
            : "Retained casebook runs for this quest since Start, up to 200. Other clients may contribute. Runs omit some errors, row contents and plan text. Submissions are from this view.",
    };
    const missing = Object.entries(record)
        .filter(([, v]) => v === null || v === "[withheld]" || v === "unknown")
        .map(([k]) => k);
    const commands = [...record.runs, ...record.submissions];
    if (!commands.length || commands.some((c) => !c.sql || c.sql === "[withheld]")) missing.push("commands");
    return { ...record, missing };
}
