import { readProgram } from "./programs.ts";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import JSON5 from "json5";
import { z } from "zod";
import { questsSchema, type Quest } from "../shared/contracts.ts";

const slug = z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/);
const text = z.string().min(1);
const chapter = z.object({ track: z.string().regex(/^[a-zA-Z]+$/), act: text });
const collection = chapter.extend({
    set: slug,
    area: text,
    format: z.enum(["result", "decision", "write", "matching"]),
    guide: text,
});
const indexSchema = z.array(z.union([chapter.extend({ include: z.array(slug).min(1) }), collection])).min(1);
const topicSchema = questsSchema.element.omit({ id: true, track: true, act: true }).strict();
const report = z.tuple([
    slug,
    text,
    text,
    text,
    text,
    text,
    text,
    z.enum(["market", "ticketing", "transfer"]).optional(),
    questsSchema.element.shape.difficulty.optional(),
    z.string().optional(),
]);
const decision = z.tuple([slug, text, text, text, text, text, text, text, text]);
const write = z.tuple([slug, text, text, text, text, text, text]);

function read<T>(path: string, schema: z.ZodType<T>): T {
    try {
        return schema.parse(JSON5.parse(readFileSync(path, "utf8")));
    } catch (cause) {
        throw new Error(`${path}: ${cause instanceof Error ? cause.message : cause}`, { cause });
    }
}

function expand(root: string, entry: z.infer<typeof collection>): Quest[] {
    const { track, act, area, guide, format, set } = entry;
    const path = join(root, "sets", set + ".json5");
    const base = { track, act, area, skill: area, lesson: [guide], starter: "", difficulty: "Independent" };
    if (format === "matching") {
        const group = z.object({ id: slug, title: text, pairs: z.array(z.tuple([text, text, text])).min(3) });
        return read(path, group.array().min(1)).map(({ id, title, pairs }) => {
            const prompts = pairs.map((p) => p[0]);
            const answers = pairs.map((p) => p[1]);
            if (new Set(answers).size !== answers.length || new Set(prompts).size !== prompts.length)
                throw Error("Duplicate pair in " + id);
            return questsSchema.element.parse({
                ...base,
                id,
                title,
                mode: "matching",
                difficulty: "Focused",
                task: "Match each situation to one option. Use every option once.",
                scene: "Review the clerk’s notes.",
                prompts,
                choices: [...answers].sort(),
                solution: JSON.stringify(answers),
                hints: [],
                review: pairs.map(([label, answer, why]) => label + " → " + answer + ". " + why).join("\n"),
            });
        });
    }
    if (format === "decision")
        return read(path, decision.array().min(1)).map(
            ([id, title, task, solution, wrongA, whyA, wrongB, whyB, review]) => {
                const choices = [solution, wrongA, wrongB];
                if (new Set(choices).size !== 3) throw Error("Duplicate option in " + id);
                // Stable per quest so a resumed attempt keeps the same labels.
                const offset = Array.from(id).reduce((sum, c) => sum + c.charCodeAt(0), 0) % 3;
                return questsSchema.element.parse({
                    ...base,
                    id,
                    title,
                    task,
                    solution,
                    review,
                    mode: "decision",
                    difficulty: "Focused",
                    scene: "Choose the best response. Record your reasoning before checking it.",
                    choices: [...choices.slice(offset), ...choices.slice(0, offset)],
                    corrections: { [wrongA]: whyA, [wrongB]: whyB },
                    hints: [],
                });
            },
        );
    if (format === "write")
        return read(path, write.array().min(1)).map(([id, title, task, solution, a, b, review]) =>
            questsSchema.element.parse({
                ...base,
                id,
                title,
                task,
                solution,
                review,
                mode: "change",
                dataset: "stock",
                hints: [a, b],
                scene: "Change only the requested rows. The grader compares both tables on two starting inventories.",
            }),
        );
    return read(path, report.array().min(1)).map(
        ([id, title, task, solution, a, b, review, dataset = "market", difficulty = "Independent", starter = ""]) =>
            questsSchema.element.parse({
                ...base,
                id,
                title,
                task,
                solution,
                review,
                mode: "result",
                ordered: true,
                dataset,
                difficulty,
                starter,
                hints: [a, b],
                scene:
                    dataset === "transfer"
                        ? "Query the supplied tables. Hidden tests change the data."
                        : dataset === "ticketing"
                          ? "Report to the theatre box office."
                          : "Prepare a report for the night market.",
            }),
    );
}

export function loadCourse(root = "content"): Quest[] {
    const index = read(join(root, "course.json5"), indexSchema);
    const ids = new Set<string>();
    const quests = index.flatMap((entry) => {
        if ("set" in entry) return expand(root, entry);
        const { track, act, include } = entry;
        return include.map((id) => {
            if (track === "Programs") {
                const { title, task, setup, solution, review, hints, kind, peerSetup, difficulty, starter } =
                    readProgram(root, id);
                return questsSchema.element.parse({
                    id,
                    track,
                    act,
                    title,
                    task,
                    setup,
                    solution,
                    review,
                    hints,
                    mode: "program",
                    area: {
                        routine: "Server programming",
                        modeling: "Modeling",
                        plans: "Plans",
                        transactions: "Transactions",
                        operations: "Operations",
                        writes: "Writes",
                    }[kind],
                    skill: act,
                    difficulty,
                    starter: starter ?? "",
                    scene: "Submit SQL for a fresh PostgreSQL 17 database.",
                    lesson: [
                        kind === "routine"
                            ? "The counter schema is first in the search path. The lab installs the supplied fixture before each submission. Submit routine definitions, triggers and their grants together. Each check runs in the same session."
                            : "The lab loads the fixture in schema counter, first in the search path. Submit up to twelve statements together in session A." +
                              (peerSetup ? " Before your script, session B runs " + peerSetup : ""),
                    ],
                });
            }
            const topic = read(join(root, track.toLowerCase(), id + ".json5"), topicSchema);
            return { id, track, act, ...topic };
        });
    });
    for (const { id } of quests) {
        if (ids.has(id)) throw new Error(`Duplicate quest ID in course.json5: ${id}`);
        ids.add(id);
    }
    const paths = join(root, "paths.json5");
    if (existsSync(paths)) {
        const pathSchema = z.object({ steps: z.tuple([slug, slug, slug, slug]), example: text });
        const byId = new Map(quests.map((q) => [q.id, q]));
        for (const { steps, example } of read(paths, pathSchema.array())) {
            for (const [i, id] of steps.entries()) {
                const quest = byId.get(id);
                if (
                    !quest ||
                    quest.area !== byId.get(steps[0])?.area ||
                    quest.difficulty !== ["Focused", "Debug", "Independent", "Transfer"][i]
                )
                    throw Error("Invalid practice path at " + id);
                if (i === 0) quest.lesson.unshift(example);
                else quest.prerequisites.push(steps[i - 1]!);
            }
        }
    }
    return quests;
}
