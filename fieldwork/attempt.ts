import { randomUUID } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { createInterface } from "node:readline";
import { z } from "zod";
import { clean } from "../shared/attempt.ts";

const inventory = readFileSync(new URL("../audit/course.tsv", import.meta.url), "utf8");
export const objectives = new Map<string, string>();
for (const row of inventory.trimEnd().split("\n")) {
    const [id, kind] = row.split("\t");
    if (id && kind && ["lab", "rehearsal", "project", "terminal", "source"].includes(kind)) objectives.set(id, kind);
}

const note = z
    .string()
    .trim()
    .min(1)
    .refine((value) => clean(value) !== "[withheld]");
const start = z.strictObject({
    format: z.literal("night-market-fieldwork-v1"),
    review: z.literal("Unverified learner record"),
    attempt: z.uuid(),
    repeatOf: z.uuid().nullable(),
    objective: z.string().refine((id) => objectives.has(id)),
    startedAt: z.iso.datetime(),
    postgresql: note.regex(/\b\d+\.\d+\b/),
    fixture: note,
    seed: note,
    prediction: note,
    before: note,
});
const finish = start
    .extend({
        finishedAt: z.iso.datetime(),
        commands: note,
        after: note,
        explanation: note,
        assistance: note,
        cleanup: note,
        evidence: note,
    })
    .refine((record) => Date.parse(record.finishedAt) >= Date.parse(record.startedAt), { path: ["finishedAt"] });

function validate<T>(schema: z.ZodType<T>, data: unknown) {
    const result = schema.safeParse(data);
    if (!result.success) {
        const fields = result.error.issues.map((issue) => issue.path.join(".") || "record");
        throw new Error("Missing, invalid or potentially sensitive fields: " + fields.join(", "));
    }
    return result.data;
}

function read(path: string) {
    try {
        return JSON.parse(readFileSync(path, "utf8")) as unknown;
    } catch {
        throw new Error("Cannot read attempt JSON.");
    }
}

function save(path: string, data: unknown) {
    try {
        writeFileSync(path, JSON.stringify(data, null, 2) + "\n", { flag: "wx", mode: 0o600 });
    } catch {
        throw new Error("Cannot create file. Choose a new path in a writable directory.");
    }
}

async function main([action, input, output, ...extra]: string[]) {
    if (action === "check" && input && !output) {
        const record = validate(finish, read(input));
        console.log(record.objective, record.review, "— check the evidence by hand.");
        return;
    }
    if (!input || !output || extra.length || !["start", "finish", "repeat"].includes(action ?? "")) {
        throw new Error("Use start ID DRAFT, finish DRAFT RECORD, repeat RECORD DRAFT or check RECORD.");
    }
    const lines = createInterface({ input: process.stdin });
    const answers = lines[Symbol.asyncIterator]();
    async function ask(prompt: string) {
        process.stderr.write(prompt + " > ");
        const answer = await answers.next();
        if (answer.done) throw new Error("Incomplete input.");
        return answer.value;
    }
    try {
        console.error("One line each. Use synthetic data only. Remove credentials and URLs before typing.");
        if (action === "finish") {
            const draft = validate(start, read(input));
            console.error(draft.objective);
            save(
                output,
                validate(finish, {
                    ...draft,
                    commands: await ask("Ordered commands or actions, failures and retries (or transcript filename)"),
                    after: await ask("Measured outcome and negative control"),
                    explanation: await ask("Why? Reconcile with prediction and rule out an alternative"),
                    assistance: await ask("Help used, including feedback, or none"),
                    cleanup: await ask("Reset steps, verification and leftovers"),
                    evidence: await ask("Local filenames and relevant lines or report fields"),
                    finishedAt: new Date().toISOString(),
                }),
            );
            return;
        }
        const prior = action === "repeat" ? validate(finish, read(input)) : null;
        const objective = prior?.objective ?? input;
        if (!objectives.has(objective)) throw new Error("Choose a practical ID from audit/course.tsv.");
        console.error(objective);
        const draft = validate(start, {
            format: "night-market-fieldwork-v1",
            review: "Unverified learner record",
            objective,
            attempt: randomUUID(),
            repeatOf: prior?.attempt ?? null,
            postgresql: await ask("Exact PostgreSQL release(s), including source and destination"),
            fixture: await ask("Fresh setup, variant and scale"),
            seed: await ask("Seed, input file or fixed scenario and revision"),
            prediction: await ask("Expected observable result and failure condition"),
            before: await ask("Measured baseline or empty starting state"),
            startedAt: new Date().toISOString(),
        });
        if (prior && prior.fixture === draft.fixture && prior.seed === draft.seed)
            throw new Error("Change the fixture or seed for a fresh repeat.");
        save(output, draft);
    } finally {
        lines.close();
    }
}

if (import.meta.main) {
    main(process.argv.slice(2)).catch((error) => {
        console.error(error.message);
        process.exitCode = 1;
    });
}
