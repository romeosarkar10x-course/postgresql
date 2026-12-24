import { readFileSync } from "node:fs";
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
    format: z.enum(["result", "decision", "write"]),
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
    z.enum(["market", "ticketing"]).optional(),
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
                    dataset === "ticketing"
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
            const topic = read(join(root, track.toLowerCase(), id + ".json5"), topicSchema);
            return { id, track, act, ...topic };
        });
    });
    for (const { id } of quests) {
        if (ids.has(id)) throw new Error(`Duplicate quest ID in course.json5: ${id}`);
        ids.add(id);
    }
    return quests;
}
