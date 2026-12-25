import { observation } from "./observations.ts";
import type { Quest } from "../shared/contracts.ts";
import type { Casebook } from "./state.ts";
import { gradeResult } from "./database.ts";
import { inspect, type Statement } from "./sql.ts";

export function investigation(
    q: Quest,
    rows: Awaited<ReturnType<Casebook["evidence"]>>,
    note: string,
    conclusion?: string,
) {
    if (!q.evidence.length) return "This investigation needs an evidence rubric before it can be assessed.";
    for (const [i, pattern] of q.evidence.entries()) {
        const match = new RegExp(pattern, "is");
        if (!rows.some((r) => !r.error && match.test(r.statement)))
            return (
                `Evidence checkpoint ${i + 1} of ${q.evidence.length} is still open. ` +
                (q.evidenceLabels[i] ?? `Complete experiment step ${i + 1} in the field guide.`)
            );
    }
    const steps: typeof rows = [];
    // Work back from the latest retry. A submit must not replace a measured count.
    const newest = [...rows].reverse();
    let index = 0;
    for (const step of [...q.evidenceSequence].reverse()) {
        const match = new RegExp(step.pattern, "is");
        index = newest.findIndex(
            (row, i) =>
                i >= index &&
                (q.id !== "two-counts" || row.action === "run") &&
                (!step.session || step.session === row.session) &&
                row.error === step.error &&
                match.test(row.statement),
        );
        if (index < 0) return "The casebook is missing a step in the experiment. " + step.label;
        steps.unshift(newest[index]!);
        index++;
    }
    if (q.id === "two-counts") {
        const counts = [1, 4, 6, 8, 11, 13].map((i) => {
            const run = steps[i]!;
            return run.rows.length === 1 ? Number(run.rows[0]?.[0] ?? NaN) : NaN;
        });
        const n = counts[0];
        if (
            n === undefined ||
            !Number.isSafeInteger(n) ||
            [n, n, n + 1, n + 1, n + 2, n + 2].some((expected, i) => expected !== counts[i])
        )
            return "Recheck the six counts in session A. Run the two experiments in order with one committed insert per experiment.";
        const report = note.match(/RR\s+(\d+)\s+(\d+)\s+(\d+)\s+RC\s+(\d+)\s+(\d+)\s+(\d+)/i);
        if (!report || report.slice(1).some((v, i) => Number(v) !== counts[i]))
            return "Record the six observed counts as RR n n n RC n n n and explain the difference.";
        note = note.replace(report[0], "");
    } else {
        const failure = observation(q.id, rows, steps);
        if (failure) return "Observed outcome: " + failure;
        const prompt = q.conclusion;
        if (!prompt) return "This investigation is missing its conclusion question.";
        if (!conclusion || !prompt.choices.includes(conclusion))
            return "Open Notes and choose a conclusion for the experiment.";
        if (conclusion !== prompt.choices[prompt.answer]) return "Revisit your conclusion in Notes. " + prompt.hint;
    }
    return note.trim().length < 20
        ? "Add a casebook explanation of at least 20 characters. Include your observation and its cause."
        : null;
}
export async function grade(q: Quest, book: Casebook, answer: Statement, note: string, conclusion?: string) {
    const rows = q.mode === "investigation" || q.requiresPlan ? await book.evidence(q.id) : [];
    if (q.mode === "investigation") return investigation(q, rows, note, conclusion);
    const problem = await gradeResult(q.solution, answer.sql, q.ordered, q.dataset);
    if (problem || !q.requiresPlan) return problem;
    const planned = rows.some((r) => {
        if (!r.explained || r.error) return false;
        try {
            return inspect(r.explained)[0]?.statement === answer.statement;
        } catch {
            return false;
        }
    });
    if (!planned) return "The result is correct. Capture a plan for this version of your SQL before signing it.";
    return note.trim().length < 20
        ? "The result and plan are ready. Record the write trade-off in your casebook."
        : null;
}
