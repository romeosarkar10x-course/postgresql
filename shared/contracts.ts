import { z } from "zod";
import { isRehearsal, type Rehearsal } from "./rehearsals.ts";
const str = z.string();
export const sessionSchema = z.enum(["A", "B"]);
export const scaleSchema = z.enum(["small", "large"]);
const actionSchema = z.enum(["run", "explain", "submit"]);
export type Session = z.infer<typeof sessionSchema>;
export type Action = z.infer<typeof actionSchema>;
export const questsSchema = z
    .array(
        z.object({
            id: str,
            title: str,
            track: str,
            act: str,
            skill: str,
            area: str.min(1),
            difficulty: z.enum(["Guided", "Focused", "Debug", "Independent", "Transfer"]),
            prerequisites: z.array(str).default([]),
            dataset: z.enum(["market", "ticketing", "transfer", "stock"]).default("market"),
            scene: str,
            task: str,
            mode: z.enum(["result", "investigation", "change", "decision", "matching", "program", "lab"]),
            prompts: z.array(str).optional(),
            setup: str.optional(),
            choices: z.array(str).optional(),
            corrections: z.record(str, str).optional(),
            starter: str,
            solution: str,
            review: str,
            ordered: z.boolean().default(false),
            requiresPlan: z.boolean().default(false),
            conclusion: z
                .object({
                    question: str.min(1),
                    choices: z
                        .array(str.min(1).max(300))
                        .length(3)
                        .refine((items) => new Set(items).size === 3),
                    answer: z.number().int().min(0).max(2),
                    hint: str.min(1),
                })
                .optional(),
            evidence: z.array(str).default([]),
            evidenceLabels: z.array(str).default([]),
            evidenceSequence: z
                .array(
                    z.object({
                        pattern: str,
                        label: str,
                        session: sessionSchema.optional(),
                        error: str.optional(),
                    }),
                )
                .default([]),
            lesson: z.array(str),
            hints: z.array(str),
            leads: z.array(z.object({ title: str, starter: str, instruction: str })).default([]),
            walkthrough: z
                .array(
                    z.object({
                        session: sessionSchema.default("A"),
                        action: actionSchema.default("run"),
                        sql: str,
                        scale: scaleSchema.optional(),
                        expectedError: str.optional(),
                        optionalError: str.optional(),
                    }),
                )
                .default([]),
        }),
    )
    .min(1);
export type Quest = z.infer<typeof questsSchema>[number];
export const draftSchema = z.object({
    sql: str,
    note: str,
    lead: str.optional(),
    conclusion: str.optional(),
    assisted: z.boolean().optional(),
});
export type Draft = z.infer<typeof draftSchema>;
export const progressSchema = z.record(
    str,
    draftSchema.extend({ completed: z.boolean(), assistedSolve: z.boolean().optional() }),
);
const planNode = z.looseObject({
    "Node Type": str,
    "Relation Name": str.optional(),
    "Plan Rows": z.number().optional(),
    "Actual Rows": z.number().optional(),
    "Actual Loops": z.number().optional(),
    get Plans(): z.ZodOptional<z.ZodArray<typeof planNode>> {
        return z.array(planNode).optional();
    },
});
const plan = z.looseObject({
    Plan: planNode,
    "Planning Time": z.number().optional(),
    "Execution Time": z.number().optional(),
});
export type Plan = z.infer<typeof plan>;
const sample = z.object({
    columns: z.array(str),
    rows: z.array(z.array(z.json())),
    elapsed_ms: z.number(),
    plan: z
        .union([plan, z.tuple([plan])])
        .transform((p) => (Array.isArray(p) ? p[0] : p))
        .optional(),
});
export const gradeSchema = z.object({ passed: z.boolean(), feedback: str });
export const tokenSchema = z.object({ token: str, generation: str });
export const evidenceSchema = z.object({
    observed: z.union([str, z.number()]).nullish(),
    statement: str,
    session: sessionSchema,
    error: str.nullable(),
    explained: str.nullable(),
});
export const snapshotSchema = sample.extend({
    sql: str,
    session: sessionSchema,
    action: actionSchema,
    explained: str.nullish(),
    error: str.optional(),
});
export const historySchema = z.array(snapshotSchema.extend({ at: str }));
export const okSchema = z.object({ ok: z.literal(true) });
export const actionIdSchema = z.object({ actionId: z.uuid() });
export const bodySchema = z.object({
    id: str,
    session: sessionSchema.default("A"),
    scale: scaleSchema.default("small"),
    sql: str.max(40000).optional(),
    note: str.max(20000).optional(),
    assisted: z.boolean().optional(),
    lead: str.max(200).optional(),
    conclusion: str.max(300).optional(),
    generation: z.uuid().optional(),
    actionId: z.uuid().optional(),
    action: z.enum(["submit", "explain"]).optional(),
});

export const rehearsalInput = z.strictObject({
    template: z.custom<Rehearsal>(isRehearsal),
    retest: z.boolean(),
});
export const rehearsalEvidence = rehearsalInput.extend({
    attempt: z.uuid(),
    startedAt: z.iso.datetime(),
    finishedAt: z.iso.datetime().optional(),
    cleanup: z.array(str),
    rows: z.number().int().positive(),
    scenario: str,
    invariant: str,
    command: str,
    output: str,
    verified: z.boolean(),
    cleanedUp: z.boolean(),
});
export const labAction = z.enum(["rehearse", "status", "start", "command", "verify", "reset", "retest", "stop"]);
export const labEvidence = z.object({
    attempt: str,
    retest: z.boolean(),
    sourceVersion: str,
    destinationVersion: str,
    startedAt: z.iso.datetime(),
    downtimeMs: z.number().int().nonnegative(),
    rows: z.number().int().positive(),
    events: z.array(z.object({ at: z.iso.datetime(), action: str, outcome: str })),
    verified: z.boolean(),
    cleanedUp: z.boolean(),
});
export const labResponse = z.object({
    retest: z.boolean(),
    evidence: labEvidence.optional(),
    rehearsal: rehearsalEvidence.optional(),
    running: z.boolean(),
    idleSeconds: z.number().optional(),
    output: str.optional(),
    passed: z.boolean().optional(),
    error: str.optional(),
});
