import { z } from "zod";
import { ResultAsync } from "neverthrow";

const str = z.string();
export const sessionSchema = z.enum(["A", "B"]);
export const scaleSchema = z.enum(["small", "large"]);
const actionSchema = z.enum(["run", "explain", "submit"]);
export type Session = z.infer<typeof sessionSchema>;
export type Action = z.infer<typeof actionSchema>;
export const questsSchema = z.array(z.object({
  id: str, title: str, track: str, act: str, skill: str, scene: str, task: str,
  mode: z.enum(["result","investigation"]), starter: str, solution: str, review: str,
  lesson: z.array(str), hints: z.array(str),
  leads: z.array(z.object({title: str, starter: str, instruction: str})).default([]),
  walkthrough: z.array(z.object({session: sessionSchema.default("A"), action: actionSchema,
    sql: str, scale: scaleSchema.optional(), expectedError: str.optional()})).default([]),
})).min(1);
export type Quest = z.infer<typeof questsSchema>[number];
export const draftSchema = z.object({sql: str, note: str, lead: str.optional()});
export type Draft = z.infer<typeof draftSchema>;
export const progressSchema = z.record(str, draftSchema.extend({completed: z.boolean()}));
export const tablesSchema = z.array(z.object({name: str, columns: z.array(z.object({name: str, type: str}))}));
const planNode = z.looseObject({
  "Node Type": str, "Relation Name": str.optional(), "Plan Rows": z.number().optional(),
  "Actual Rows": z.number().optional(), "Actual Loops": z.number().optional(),
  get Plans(): z.ZodOptional<z.ZodArray<typeof planNode>> { return z.array(planNode).optional(); },
});
const plan = z.looseObject({Plan: planNode, "Planning Time": z.number().optional(), "Execution Time": z.number().optional()});
export type Plan = z.infer<typeof plan>;
const sample = z.object({columns: z.array(str), rows: z.array(z.array(z.json())), elapsed_ms: z.number(),
  plan: z.union([plan,z.tuple([plan])]).transform(p => Array.isArray(p) ? p[0] : p).optional()});
export const resultSchema = sample.extend({feedback: str, truncated: z.boolean(), passed: z.boolean().optional()});
export const historySchema = z.array(sample.loose().extend({sql: str, at: str, session: sessionSchema, action: actionSchema}));
export type QueryResult = z.infer<typeof resultSchema>;
export const okSchema = z.object({ok: z.literal(true)});

type Payload = {id: string} & (Draft | {session: Session} | {scale: z.infer<typeof scaleSchema>} |
  {sql: string, action: Action, note: string, session: Session});

export function request<T>(path: string, schema: z.ZodType<T>, body?: Payload) {
  async function fetchData() {
    const response = await fetch("/api/" + path, body ? {method:"POST",
      headers:{"Content-Type":"application/json"}, body: JSON.stringify(body)} : {});
    const json: unknown = await response.json();
    if (!response.ok) {
      const error = z.object({error: str}).safeParse(json);
      throw new Error(error.success ? error.data.error : "Request failed (" + response.status + ").");
    }
    const parsed = schema.safeParse(json);
    if (!parsed.success) throw new Error("Unexpected data from the workshop (" + path + ").");
    return parsed.data;
  }
  return ResultAsync.fromPromise(fetchData(), (error: unknown) => error instanceof Error ? error.message : "Connection lost.");
}
export function preference<T>(key: string, schema: z.ZodType<T>, fallback: T): T {
  try {
    const result = schema.safeParse(JSON.parse(localStorage.getItem("night-market:" + key) ?? "null"));
    return result.success ? result.data : fallback;
  } catch { return fallback; }
}
export function store(key: string, value: unknown) {
  try { localStorage.setItem("night-market:" + key, JSON.stringify(value)); } catch { /* Server drafts remain available. */ }
}
