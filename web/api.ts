import { z } from "zod";
import { ResultAsync } from "neverthrow";

export * from "../shared/contracts";
const str = z.string();
type Payload = { id: string } & Record<string, unknown>;
export function request<T>(path: string, schema: z.ZodType<T>, body?: Payload) {
    async function fetchData() {
        const response = await fetch(
            "/api/" + path,
            body
                ? {
                      method: "POST",
                      headers: { "Content-Type": "application/json" },
                      body: JSON.stringify(body),
                  }
                : {},
        );
        const json: unknown = await response.json();
        if (!response.ok) {
            const error = z.object({ error: str }).safeParse(json);
            throw new Error(error.success ? error.data.error : "Request failed (" + response.status + ").");
        }
        const parsed = schema.safeParse(json);
        if (!parsed.success) throw new Error("Unexpected data from the workshop (" + path + ").");
        return parsed.data;
    }
    return ResultAsync.fromPromise(fetchData(), (error: unknown) =>
        error instanceof Error ? error.message : "Connection lost.",
    );
}
export function preference<T>(key: string, schema: z.ZodType<T>, fallback: T): T {
    try {
        const result = schema.safeParse(JSON.parse(localStorage.getItem("night-market:" + key) ?? "null"));
        return result.success ? result.data : fallback;
    } catch {
        return fallback;
    }
}
export function store(key: string, value: unknown) {
    try {
        localStorage.setItem("night-market:" + key, JSON.stringify(value));
    } catch {
        /* Server drafts remain available. */
    }
}
