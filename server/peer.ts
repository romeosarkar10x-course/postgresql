import type { DriverConnection, AccessProfile, DatabaseDriver } from "@uidex-kit/server";
import type { QueryId, QueryPage, RpcError } from "@uidex-kit/protocol";
import { postgresDriver } from "@uidex-kit/driver-postgres";
import { errAsync, okAsync, ResultAsync } from "neverthrow";
import { randomUUID } from "node:crypto";
import { config, type Lab } from "./database.ts";
import { inspect, LabError, type Statement } from "./sql.ts";
import { grade } from "./grading.ts";
import { snapshotSchema, type Quest, type Session, type Action } from "../shared/contracts.ts";
import type { Casebook } from "./state.ts";

type Intent = {
    id: string;
    answer: Statement;
    note: string;
    conclusion: string | undefined;
    action: "explain" | "submit";
    confirmed: boolean;
    expires: number;
};
type Run = {
    parts: Statement[];
    start: number;
    action: Action;
    intent?: Intent;
};
type Sample = Pick<QueryPage, "rows" | "columns"> & { affectedRows?: number | null; rowCount?: number };
const denied = (message: string) => errAsync<never, RpcError>({ kind: "permission", message });
const prefix = "EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ";

export function peer(q: Quest, label: Session, lab: Lab, book: Casebook) {
    const generation = randomUUID();
    let closed = false,
        opened = false;
    let connection: DriverConnection | undefined;
    let idle: NodeJS.Timeout | undefined;
    function touch() {
        if (closed) return;
        clearTimeout(idle);
        idle = setTimeout(() => void close().catch(() => {}), 30 * 60 * 1000).unref();
    }
    let intent: Intent | undefined;
    const pending = new Map<QueryId, Run>();
    const visible = ({ schema }: { schema?: string | undefined }) =>
        schema === lab.schema || schema === "pg_catalog" || schema === "information_schema";
    async function record(run: Run, part: Statement, sample?: Sample, error?: string) {
        if (closed || (error && error !== "55P03" && error !== "40001")) return;
        // UIDEX generates this exact quoted SELECT when a Data tab opens.
        if (run.action === "run" && /^SELECT \* FROM "(?:[^"]|"")+"\."(?:[^"]|"")+" LIMIT 2000;$/.test(part.sql))
            return;
        const cell = sample?.rows[0]?.[0];
        let plan;
        if (part.kind === "ExplainStmt" && typeof cell === "string") {
            try {
                plan = snapshotSchema.shape.plan.safeParse(JSON.parse(cell)).data;
            } catch {
                /* text EXPLAIN */
            }
        }
        let rows = plan
            ? []
            : (sample?.rows.slice(0, 4).map((row) => row.map((v) => (v && typeof v === "object" ? v.value : v))) ?? []);
        if (JSON.stringify(rows).length > 16000) rows = [["(large value omitted from casebook)"]];
        await book.record(q.id, part.statement, {
            session: label,
            action: run.action,
            affectedRows: sample?.affectedRows ?? sample?.rowCount,
            sql: run.intent?.answer.sql ?? part.sql,
            elapsed_ms: Math.round((performance.now() - run.start) * 100) / 100,
            columns: error ? ["SQLSTATE"] : (sample?.columns.map((c) => c.name) ?? []),
            rows: error ? [[error]] : rows,
            explained: part.explained,
            plan,
            error,
        });
        if (!error && run.intent) run.intent.confirmed = true;
    }
    async function failure(run: Run, error: RpcError) {
        // The driver numbers script failures after collecting each preceding statement.
        const number = /^Statement (\d+): /.exec(error.message);
        const index = number ? Number(number[1]) - 1 : 0;
        if (error.kind === "database" && error.sqlState && run.parts[index] && (number || run.parts.length === 1)) {
            try {
                for (const part of run.parts.slice(0, index)) await record(run, part);
                await record(run, run.parts[index]!, undefined, error.sqlState);
            } catch {
                return { ...error, message: error.message + " Casebook unavailable. The run could not be saved." };
            }
        }
        if (error.sqlState === "25P02")
            return {
                ...error,
                message: error.message + " Run ROLLBACK in this session.",
            };
        if (number)
            return {
                ...error,
                message: error.message + " Earlier commits can persist. Run ROLLBACK if the transaction failed.",
            };
        return error;
    }
    function saved<T>(result: T, write: Promise<void>) {
        return ResultAsync.fromPromise(write, (): RpcError => ({
            kind: "outcomeUnknown",
            message: "SQL ran but the casebook save could not be confirmed. Check the database before retrying.",
        })).map(() => result);
    }
    function wrap(raw: DriverConnection): DriverConnection {
        connection = raw;
        touch();
        return {
            ...raw,
            catalog: (b) => raw.catalog(b).map((rows) => rows.filter(visible)),
            routines: () => raw.routines!().map((rows) => rows.filter(visible)),
            execute(sql, script) {
                if (closed)
                    return errAsync({
                        kind: "disconnect" as const,
                        message: "Session expired. Reconnect before running SQL.",
                    });
                touch();
                // UIDEX's editor runs this single-use marker, keeping Stop and paging on
                // the same connection. Only the server supplies the SQL for that action.
                const marker = /^\/\*ledger:([\w-]+)\*\/$/.exec(sql);
                const action = marker ? intent : undefined;
                if (marker) {
                    if (!action || action.id !== marker[1] || script || Date.now() > action.expires)
                        return denied("Expired action.");
                    action.expires = 0;
                    sql = (action.action === "explain" ? prefix : "") + action.answer.sql;
                }
                let parts;
                try {
                    parts = inspect(sql, script);
                } catch (e) {
                    return denied(e instanceof Error ? e.message : "Invalid SQL.");
                }
                const run: Run = {
                    parts,
                    start: performance.now(),
                    action: action?.action ?? "run",
                    ...(action && { intent: action }),
                };
                return raw
                    .execute(sql, script)
                    .map(({ queryId }) => {
                        // UIDEX allows four simultaneous handles and expires idle results.
                        pending.set(queryId, run);
                        setTimeout(() => pending.delete(queryId), 65000).unref();
                        return { queryId };
                    })
                    .mapErr((e) => failure(run, e));
            },
            fetch(id, limit) {
                touch();
                const run = pending.get(id);
                return raw
                    .fetch(id, limit)
                    .andThen((page) =>
                        run && pending.delete(id) ? saved(page, record(run, run.parts[0]!, page)) : okAsync(page),
                    )
                    .mapErr((e) => (run && pending.delete(id) ? failure(run, e) : e));
            },
            scriptResult(id) {
                touch();
                const run = pending.get(id);
                return raw.scriptResult!(id)
                    .andThen((results) => {
                        if (!run || !pending.delete(id)) return okAsync(results);
                        return saved(
                            results,
                            (async () => {
                                for (const [i, result] of results.entries()) await record(run, run.parts[i]!, result);
                            })(),
                        );
                    })
                    .mapErr((e) => (run && pending.delete(id) ? failure(run, e) : e));
            },
            closeQuery(id, cancel) {
                pending.delete(id);
                return raw.closeQuery(id, cancel);
            },
            close,
        };
    }
    async function close() {
        closed = true;
        clearTimeout(idle);
        pending.clear();
        await connection?.close();
    }
    const driver: DatabaseDriver = {
        connect(mode) {
            if (closed || opened || mode !== "fullSql") return denied("Request a new Full SQL session.");
            opened = true;
            return postgresDriver(config(lab, label))
                .connect(mode)
                .andThen((raw) => {
                    if (closed) {
                        void raw.close();
                        return denied("Session expired.");
                    }
                    return okAsync(wrap(raw));
                });
        },
    };
    const profile: AccessProfile = {
        fullSql: driver,
        readOnly: { connect: () => denied("Use the course Full SQL session.") },
    };
    return {
        generation,
        profile,
        close,
        start(action: Intent["action"], sql: string, note: string, conclusion?: string) {
            if (!connection || closed) throw new LabError("Reconnect to the lab.");
            if (action === "submit" && q.mode === "change") throw new LabError("Use the isolated change grader.");
            const answer = inspect(sql)[0]!;
            if ((action === "explain" || q.mode === "result") && answer.kind !== "SelectStmt")
                throw new LabError("Enter one SELECT query.");
            intent = {
                id: randomUUID(),
                answer,
                note,
                conclusion,
                action,
                confirmed: false,
                expires: Date.now() + 30000,
            };
            return { actionId: intent.id };
        },
        async finish(id: string) {
            if (closed || !intent?.confirmed || id !== intent.id)
                throw new LabError("Action was not confirmed. Inspect the result before retrying.");
            const { answer, note, action, conclusion } = intent;
            intent = undefined;
            if (action === "explain") return { passed: false, feedback: "Plan saved." };
            const problem = await grade(q, book, answer, note, conclusion);
            if (closed) throw new LabError("Session changed during grading.");
            if (!problem) await book.save(q.id, {}, true);
            return {
                passed: !problem,
                feedback:
                    problem ??
                    (q.mode === "result"
                        ? "Signed off. Values, duplicate counts and requested ordering match on both fixtures."
                        : "Recorded the experiment steps and your explanation. Compare your reasoning with the worked review."),
            };
        },
    };
}
