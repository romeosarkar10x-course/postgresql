import { readFileSync } from "node:fs";
import { join } from "node:path";
import JSON5 from "json5";
import { z } from "zod";
import { questsSchema } from "../shared/contracts.ts";

const slug = z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/);
const indexSchema = z
    .array(
        z.object({
            track: z.string().regex(/^[a-zA-Z]+$/),
            act: z.string().min(1),
            include: z.array(slug).min(1),
        }),
    )
    .min(1);
const topicSchema = questsSchema.element.omit({ id: true, track: true, act: true }).strict();

function read<T>(path: string, schema: z.ZodType<T>): T {
    try {
        return schema.parse(JSON5.parse(readFileSync(path, "utf8")));
    } catch (cause) {
        throw new Error(`${path}: ${cause instanceof Error ? cause.message : cause}`, { cause });
    }
}

export function loadCourse(root = "content") {
    const index = read(join(root, "course.json5"), indexSchema);
    const ids = new Set<string>();
    return index.flatMap(({ track, act, include }) =>
        include.map((id) => {
            if (ids.has(id)) throw new Error(`Duplicate quest ID in course.json5: ${id}`);
            ids.add(id);
            const topic = read(join(root, track.toLowerCase(), id + ".json5"), topicSchema);
            return { id, track, act, ...topic };
        }),
    );
}
