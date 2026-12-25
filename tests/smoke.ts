import { programUrl } from "../server/program-url.ts";
import { investigationProbes } from "./investigation-probes.ts";
import { programAnswers } from "./program-probes.ts";
import { changeAnswers } from "./change-probes.ts";
import { reportAnswers } from "./report-probes.ts";
import pg from "pg";
import { loadCourse } from "../server/course.ts";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import WebSocket from "ws";
import { DatabaseClient } from "@uidex-kit/client";
import { connectWebSocket } from "@uidex-kit/transport-ws/browser";
import type { Result } from "neverthrow";
import {
    questsSchema,
    type Session,
    historySchema,
    progressSchema,
    tokenSchema,
    actionIdSchema,
    gradeSchema,
} from "../shared/contracts.ts";

const changes = new Set(
    loadCourse()
        .filter((q) => q.mode === "change")
        .map((q) => q.id),
);
const origin = "http://127.0.0.1:18000";
const state = mkdtempSync(join(tmpdir(), "ledger-"));
Object.assign(globalThis, {
    WebSocket: class extends WebSocket {
        constructor(url: URL) {
            super(url, { origin });
        }
    },
});
function launch() {
    const child = spawn(process.execPath, ["server/app.ts"], {
        env: { ...process.env, TURSO_DATABASE_URL: "", TURSO_AUTH_TOKEN: "", PORT: "18000", STATE_DIR: state },
        stdio: ["ignore", "pipe", "inherit"],
    });
    return {
        ready: Promise.race([
            once(child.stdout, "data"),
            once(child, "exit").then(() => {
                throw Error("Startup failed");
            }),
        ]),
        stop: async () => {
            if (child.exitCode === null && child.signalCode === null) {
                child.kill();
                await once(child, "exit");
            }
        },
    };
}
async function api(path: string, body?: object) {
    const res = await fetch(
        origin + "/api/" + path,
        body
            ? {
                  method: "POST",
                  headers: { origin, "Content-Type": "application/json" },
                  body: JSON.stringify(body),
              }
            : {},
    );
    const data: unknown = await res.json();
    assert(res.ok, JSON.stringify(data));
    return data;
}
function unwrap<T, E>(result: Result<T, E>): T {
    if (result.isErr()) throw Error(JSON.stringify(result.error));
    return result.value;
}
const sessions = new Map<Session, Awaited<ReturnType<typeof open>>>();
async function open(id: string, session: Session) {
    const { token, generation } = tokenSchema.parse(await api("token", { id, session }));
    const endpoint = origin.replace("http", "ws") + "/rpc";
    const client = new DatabaseClient(unwrap(await connectWebSocket(endpoint, token)));
    unwrap(await client.initialize());
    const { connectionId } = unwrap(
        await client.request("connection.open", {
            profile: "ledger",
            mode: "fullSql",
        }),
    );
    const base = { id, session, generation };
    async function start(sql: string, script = false) {
        return unwrap(
            await client.request("query.execute", {
                connectionId,
                sql,
                ...(script && { script: true as const }),
            }),
        );
    }
    async function run(sql: string, expected?: string, optional?: string) {
        const handle = await start(sql);
        const result = await client.request("query.fetch", {
            connectionId,
            ...handle,
        });
        if (result.isErr() && result.error.sqlState && [expected, optional].includes(result.error.sqlState)) return [];
        assert(!expected, "Expected " + expected);
        const page = unwrap(result);
        if (!page.done) unwrap(await client.request("query.close", { connectionId, ...handle }));
        return page.rows;
    }
    async function action(action: "explain" | "submit", sql: string, note = "", conclusion?: string) {
        if (action === "submit" && changes.has(id)) return gradeSchema.parse(await api("change", { ...base, sql }));
        const { actionId } = actionIdSchema.parse(await api("action", { ...base, action, sql, note, conclusion }));
        await run("/*ledger:" + actionId + "*/");
        return gradeSchema.parse(await api("finish", { ...base, actionId }));
    }
    return { run, action, client, connectionId, start, token, endpoint, base };
}
async function session(id: string, label: Session = "A") {
    if (!sessions.has(label)) sessions.set(label, await open(id, label));
    return sessions.get(label)!;
}
function close() {
    for (const s of sessions.values()) s.client.dispose();
    sessions.clear();
}
async function reset(id: string, scale = "small") {
    await api("reset", { id, scale });
    close();
}
const note = "Verified the paired runs and recorded the observation for the course replay.";
const first = "the-extra-receipts";
const mistakes: Record<string, [string, string]> = {
    "storage-policy": ["a.attstorage<>t.typstorage", "false"],
    "tag-containment": ["min(x.pos) FILTER (WHERE x.tag='access')", "CASE WHEN bool_or(x.tag='access') THEN 1 END"],
    "slug-cleanup": [",'g')) slug", ")) slug"],
    "stage-order": ["status::order_stage", "status"],
    "reset-counters": [" AND ms_after>=ms_before", ""],
    "fk-index-audit": [" AND x.indpred IS NULL", ""],
    "anonymous-orders": ["count(o.id)", "count(*)"],
    "unpaid-customers": [
        "NOT EXISTS (SELECT FROM orders o WHERE o.customer_id=c.id AND",
        "c.id NOT IN (SELECT customer_id FROM orders o WHERE",
    ],
    "capture-gaps": [" AND p.status='captured'", ""],
    "safe-ratios": ["::numeric", ""],
    "march-boundary": ["placed_at <", "placed_at <="],
    "latest-capture": ["WHERE status='captured'", "WHERE status IN ('captured','failed')"],
    "repeat-buyers": ["DISTINCT merchant_id", "merchant_id"],
    "daily-gaps": ["count(o.id)", "count(*)"],
    "running-balance": ["placed_at,id ROWS UNBOUNDED PRECEDING", "placed_at"],
    "reconcile-lines": ["LEFT JOIN", "JOIN"],
};
async function exercise() {
    const quests = questsSchema.parse(await api("quests"));
    assert.deepEqual(quests, loadCourse());
    assert.equal(quests[0]?.id, first);
    for (const id of [
        ...Object.keys(mistakes),
        ..."the-extra-receipts the-empty-stall payout-sheet first-three next-ferry workload-watch second-port temporal-contracts cohort-book catalogue-search batch-manifests".split(
            " ",
        ),
    ])
        assert.equal(quests.find((q) => q.id === id)?.mode, "result", id);
    for (const id of "ledger-inventory plan-trail gate-index fair-skew blocked-clerk two-counts query-path heap-visit sort-spill ledger-growth last-commit event-archives planner-desk cargo-ingest night-watch merchant-window recovery-watch".split(
        " ",
    ))
        assert.equal(quests.find((q) => q.id === id)?.mode, "investigation", id);
    assert.match(await (await fetch(origin)).text(), /The Night/);
    assert.equal(
        (
            await fetch(origin + "/api/token", {
                method: "POST",
                headers: { origin: "http://localhost:18000" },
            })
        ).status,
        403,
    );
    await reset(first);
    const a = await session(first);
    assert((await connectWebSocket(a.endpoint, a.token)).isErr());
    const { client, connectionId } = a;
    const catalog = () => client.request("catalog.list", { connectionId });
    const columns = unwrap(await catalog());
    assert(columns.some((c) => c.table === "orders"));
    assert.equal(new Set(columns.map((c) => c.schema)).size, 1);
    assert.deepEqual(
        (
            await a.run(
                "SELECT count(*) AS joined_rows,count(DISTINCT o.id) FROM orders o JOIN payments p ON o.id=p.order_id WHERE o.status='paid'",
            )
        )[0]?.map((v) => (typeof v === "object" && v ? v.value : v)),
        ["127", "100"],
    );
    assert(!(await a.action("submit", "SELECT 42 AS wrong")).passed);
    await a.action("explain", "SELECT id FROM orders LIMIT 1");
    const history = async () => historySchema.parse(await api("history?id=" + first));
    assert((await history())[0]?.plan);
    const forbidden = await client.request("query.execute", {
        connectionId,
        sql: "CREATE TABLE forbidden(i int); SET ROLE postgres",
        script: true,
    });
    assert(forbidden.isErr() && !forbidden.error.sqlState);
    assert(!unwrap(await catalog()).some((c) => c.table === "forbidden"));
    assert(
        (
            await client.request("connection.open", {
                profile: "ledger",
                mode: "readOnly",
            })
        ).isErr(),
    );
    await a.run("SELECT * FROM ledger_grade_hidden.orders", "42501");
    const handles = [];
    for (let i = 0; i < 4; i++) handles.push(await a.start("SELECT 1; SELECT 2", true));
    await assert.rejects(a.start("SELECT 3"));
    for (const h of handles) unwrap(await client.request("query.close", { connectionId, ...h }));
    assert(
        (
            await client.request("query.scriptResult", {
                connectionId,
                ...handles[0]!,
            })
        ).isErr(),
    );
    const script = await a.start("SELECT ';'; SELECT 1/0", true);
    const error = await client.request("query.scriptResult", {
        connectionId,
        ...script,
    });
    assert(
        error.isErr() && error.error.sqlState === "22012" && error.error.message.includes("Statement 2"),
        JSON.stringify(error),
    );
    assert.equal((await history())[0]?.sql, "SELECT ';'");
    const successful = await a.start("SELECT 11; SELECT 22;", true);
    assert.equal(
        unwrap(
            await client.request("query.scriptResult", {
                connectionId,
                ...successful,
            }),
        ).length,
        2,
    );
    assert.deepEqual(
        (await history()).slice(0, 2).map((r) => r.sql),
        ["SELECT 22", "SELECT 11"],
    );
    await a.run("BEGIN");
    await a.run("SELECT 1/0", "22012");
    await a.run("SELECT 1", "25P02");
    await a.run("ROLLBACK");
    await a.run("CREATE TABLE receipt_probe(i int)");
    assert(unwrap(await catalog()).some((c) => c.table === "receipt_probe"));
    const handle = await a.start("INSERT INTO receipt_probe SELECT generate_series(1,201) RETURNING i");
    for (let i = 0; i < 3; i++) unwrap(await client.request("query.fetch", { connectionId, ...handle }));
    assert.equal((await history()).filter((h) => h.sql.startsWith("INSERT INTO receipt_probe")).length, 1);
    const sleep = await a.start("SELECT pg_sleep(6)");
    const waiting = client.request("query.fetch", { connectionId, ...sleep });
    const b = await session(first, "B");
    assert.notDeepEqual(await b.run("SELECT pg_backend_pid()"), []);
    unwrap(await client.request("query.cancel", { connectionId, ...sleep }));
    assert((await waiting).isErr());
    assert.notDeepEqual(await a.run("SELECT pg_backend_pid()"), await b.run("SELECT pg_backend_pid()"));
    assert.deepEqual(await a.run("SELECT count(*)::int FROM pg_stat_activity WHERE usename=current_user"), [[4]]);
    const stale = tokenSchema.parse(await api("token", { id: first, session: "B" }));
    const attempt = actionIdSchema.parse(await api("action", { ...a.base, action: "submit", sql: "SELECT 1" }));
    await api("reset", { id: first, scale: "large" });
    assert((await connectWebSocket(a.endpoint, stale.token)).isErr());
    await assert.rejects(a.start("SELECT 1"));
    await assert.rejects(api("finish", { ...a.base, ...attempt }));
    close();
    assert.deepEqual(await (await session(first)).run("SELECT count(*)::int FROM orders"), [[60101]]);
    await reset(first);
    const lost = await session(first);
    const fatal = await lost.start("SELECT pg_terminate_backend(pg_backend_pid())");
    const outcome = await lost.client.request("query.fetch", {
        connectionId: lost.connectionId,
        ...fatal,
    });
    assert(outcome.isErr() && outcome.error.kind === "outcomeUnknown", JSON.stringify(outcome));
    close();
    assert.deepEqual(await (await session(first)).run("SELECT count(*)::int FROM orders"), [[101]]);
    close();
    for (const q of quests) {
        const { id, walkthrough } = q;
        if (q.mode === "lab") {
            await assert.rejects(api("token", { id }));
            await assert.rejects(api("lab/start", { id, image: "postgres" }));
            continue; // Live Docker tests run separately with the opt-in Compose override.
        }
        if (q.mode === "program" || q.mode === "matching") {
            const submit = async (sql: string) => gradeSchema.parse(await api(q.mode, { id, sql }));
            if (q.mode === "matching") {
                const answers: string[] = JSON.parse(q.solution);
                const wrong = await submit(JSON.stringify([...answers.slice(1), answers[0]]));
                assert(!wrong.passed && wrong.feedback.includes(q.prompts![0]!), id);
            } else {
                const answers = programAnswers(q);
                const bad = await submit(answers.mistake);
                assert(!bad.passed, id + " accepted " + answers.mistake);
                assert.equal(bad.feedback, answers.reason, id + " " + bad.feedback);
                const good = await submit(answers.alternative);
                assert(good.passed, id + " alternative " + good.feedback);
                if (q.difficulty === "Debug") {
                    const broken = await submit(q.starter);
                    assert(!broken.passed && !broken.feedback.startsWith("Submit up to"), id + " " + broken.feedback);
                }
                const mistakes: Record<string, string> = {
                    "research-observations": q.solution.replace("photons>=0", "photons>0"),
                    "vendor-links": q.solution.replace("ON DELETE RESTRICT", "ON DELETE CASCADE"),
                    "journal-access": q.solution.replace("FORCE ROW LEVEL SECURITY", "NO FORCE ROW LEVEL SECURITY"),
                    "busy-dispatch": "UPDATE job SET taken=true WHERE id=2",
                    "restore-serial": "SELECT setval(pg_get_serial_sequence('slip','id'),91)",
                    "east-policy": q.solution.replace("ALTER TABLE receipt FORCE ROW LEVEL SECURITY;", ""),
                    "shift-swap": q.solution.replace("DEFERRABLE INITIALLY IMMEDIATE", ""),
                    "joint-frequencies": q.solution.split("ANALYZE")[0]!,
                };
                if (mistakes[id]) assert(!(await submit(mistakes[id])).passed, id);
                if (id === "freight-brackets") {
                    for (const sql of [
                        "SELECT 1",
                        "CREATE TABLE other(id int)",
                        q.solution.replace("IMMUTABLE", "VOLATILE"),
                    ]) {
                        assert(!(await submit(sql)).passed, sql);
                    }
                    const timeout = await submit(
                        "CREATE FUNCTION pallet_count(integer) RETURNS integer LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_sleep(10); RETURN 0; END $$;",
                    );
                    assert.match(timeout.feedback, /timeout/);
                }
                if (id === "harbor-alert") {
                    const silent = await submit(q.solution.replace("boat_arrived", "other_channel"));
                    assert(!silent.passed && silent.feedback.includes("notification delivery"));
                }
            }
            const result = await submit(q.solution);
            assert(result.passed, id + " " + result.feedback);
            console.log("Passed", id);
            continue;
        }
        if (q.mode === "decision") {
            for (const sql of [...Object.keys(q.corrections!), q.solution]) {
                const result = gradeSchema.parse(await api("decision", { id, sql }));
                assert.equal(result.passed, sql === q.solution, id);
                assert(result.feedback.length > 10, id);
            }
            continue;
        }
        if (q.mode === "investigation") {
            const probes = investigationProbes(q);
            for (const steps of [probes.alternative, probes.mistake, walkthrough]) {
                await reset(id, steps[0]?.scale);
                for (const [i, step] of steps.entries()) {
                    if (i && step.scale) await reset(id, step.scale);
                    const s = await session(id, step.session);
                    if (step.action === "explain") await s.action("explain", step.sql);
                    else await s.run(step.sql, step.expectedError, step.optionalError);
                }
                if (steps === walkthrough) break;
                const result = await (
                    await session(id)
                ).action(
                    "submit",
                    steps.at(-1)!.action === "run" && /^select/i.test(steps.at(-1)!.sql)
                        ? steps.at(-1)!.sql
                        : q.solution,
                    id === "two-counts" ? "RR 101 101 102 RC 102 103 103 " + note : note,
                    q.conclusion?.choices[q.conclusion.answer],
                );
                if (steps === probes.alternative) assert(result.passed, id + " alternative " + result.feedback);
                else {
                    assert(!result.passed, id + " accepted wrong observation");
                    assert.match(
                        result.feedback,
                        /^(Observed outcome|Recheck the six counts)/,
                        id + " " + result.feedback,
                    );
                }
            }
        }
        const s = await session(id);
        if (q.act.startsWith("MariaDB migration") && q.difficulty === "Transfer") {
            const mistakes: Record<string, [string, string]> = {
                "port-plan-order": ["priority=0,priority", "priority"],
                "port-sold-minus-held": ["EXCEPT SELECT", "EXCEPT ALL SELECT"],
                "port-course-leader": ["NULLS LAST,id", "NULLS LAST,id DESC"],
                "port-return-network": ["LEFT JOIN pairs", "JOIN pairs"],
                "port-crate-fractions": ["kg::numeric/8", "(kg/8)::numeric"],
            };
            const [before, after] = mistakes[id]!;
            const wrong = await s.action("submit", q.solution.replace(before, after));
            assert(!wrong.passed, id);
            if (id === "port-return-network") assert.match(wrong.feedback, /Hidden fixture/);
        }
        if (id === "repair-line-credit") {
            const fixed = await s.action(
                "submit",
                "SELECT id merchant_id,0 partial_orders,0 shortfall FROM merchants ORDER BY id",
            );
            assert(!fixed.passed && fixed.feedback.includes("Hidden fixture"), fixed.feedback);
        }
        if (id === "meter-rollover") {
            const fixed = await s.action(
                "submit",
                "SELECT * FROM (VALUES ('A',12,1),('B',0,0),('C',0,0)) AS fixed(device,units,rollovers) ORDER BY device",
            );
            assert(!fixed.passed && fixed.feedback.includes("Hidden fixture"), fixed.feedback);
        }
        if (q.difficulty === "Debug" || (q.area === "Mixed" && q.difficulty === "Transfer" && q.starter)) {
            const attempt = await s.action("submit", q.starter);
            assert(!attempt.passed, id);
            if (id === "tag-conversion") assert.match(attempt.feedback, /Hidden fixture/);
        }
        if (q.mode === "change") {
            if (q.area === "Writes") assert(!(await s.action("submit", "UPDATE stock SET units=units")).passed, id);
            const answers = changeAnswers(q);
            const bad = await s.action("submit", answers.mistake);
            assert(!bad.passed, id + " accepted " + answers.mistake);
            assert.match(bad.feedback, answers.reason, id + " " + bad.feedback);
            const good = await s.action("submit", answers.alternative);
            assert(good.passed, id + " alternative " + good.feedback);
            assert(!(await s.action("submit", q.solution + " CREATE TABLE unrelated(id int)")).passed);
        }
        if (id === "replay-credit") {
            const partial = await s.action(
                "submit",
                "INSERT INTO staging VALUES(2,0,4) ON CONFLICT DO NOTHING; UPDATE stock SET units=units+2 WHERE id=2",
            );
            assert(!partial.passed);
            assert.match(partial.feedback, /^Visible fixture • Check stock in key order/);
        }
        if (id === "debt-receipts")
            assert.match(
                (await s.action("submit", "UPDATE stock SET units=-units WHERE units<0")).feedback,
                /RETURNING/,
            );
        if (id === "stock-floor") {
            for (const bad of [
                "SELECT 0",
                "UPDATE stock SET units=0 WHERE units<0",
                "DELETE FROM stock;ALTER TABLE stock ADD CHECK(units>=0)",
                "UPDATE stock SET units=0 FROM pg_sleep(4)",
            ])
                assert(!(await s.action("submit", bad)).passed, bad);
            assert.deepEqual(await s.run("SELECT units FROM stock WHERE id=1"), [[-2]]);
        }
        if (id === "stock-import")
            assert(
                !(
                    await s.action(
                        "submit",
                        q.solution.replace("units=excluded.units", "units=stock.units+excluded.units"),
                    )
                ).passed,
            );
        const mistake = mistakes[id];
        if (mistake) {
            const bad = await s.action("submit", q.solution.replace(...mistake));
            assert(!bad.passed, id);
            if (id === "march-boundary") {
                assert.match(bad.feedback, /Hidden fixture/);
                assert(
                    (
                        await s.action(
                            "submit",
                            "SELECT id AS order_id FROM orders WHERE date_trunc('month',placed_at AT TIME ZONE 'UTC')=date '2025-02-01' ORDER BY 1",
                        )
                    ).passed,
                );
            }
        }
        if (q.mode === "result") {
            const answers = reportAnswers(q);
            const bad = await s.action("submit", answers.mistake, note);
            assert(!bad.passed, id + " accepted " + answers.mistake);
            // A SQL error, column mismatch or missing plan is insufficient evidence.
            assert.match(bad.feedback, /^(?:Rows match on the )?(?:Visible|Hidden) fixture/, id + " " + bad.feedback);
            if (q.requiresPlan) await s.action("explain", answers.alternative);
            const good = await s.action("submit", answers.alternative, note);
            assert(good.passed, id + " alternative " + good.feedback);
        }
        if (q.requiresPlan) {
            assert(!(await s.action("submit", q.solution, note)).passed);
            await s.action("explain", q.solution);
        }
        if (q.requiresPlan || q.mode === "investigation") assert(!(await s.action("submit", q.solution)).passed);
        if (q.conclusion) {
            const wrong = q.conclusion.choices[(q.conclusion.answer + 1) % 3]!;
            assert.match((await s.action("submit", q.solution, note)).feedback, /choose a conclusion/);
            assert.equal(
                (await s.action("submit", q.solution, note, wrong)).feedback,
                "Revisit your conclusion in Notes. " + q.conclusion.hint,
            );
        }
        if (id === "two-counts")
            assert(!(await s.action("submit", q.solution, "RR 101 102 102 RC 102 103 103 " + note)).passed);
        const result = await s.action(
            "submit",
            q.solution,
            id === "two-counts" ? "RR 101 101 102 RC 102 103 103 " + note : note,
            q.conclusion?.choices[q.conclusion.answer],
        );
        assert(result.passed, id + " " + result.feedback);
        console.log("Passed", id);
        close();
    }
    const admin = new pg.Client({ connectionString: programUrl() });
    await admin.connect();
    try {
        for (const query of [
            "SELECT datname FROM pg_database WHERE datname ~ '^routine_[0-9a-f]{24}$'",
            "SELECT rolname FROM pg_roles WHERE rolname ~ '^routine_[0-9a-f]{24}$'",
        ])
            assert.deepEqual((await admin.query(query)).rows, []);
    } finally {
        await admin.end();
    }
    await reset("ticket-fees", "large");
    assert.deepEqual(await (await session("ticket-fees")).run("SELECT count(*)::int FROM tickets"), [[60003]]);
    await reset("ticket-fees");
    assert.deepEqual(await (await session("ticket-fees")).run("SELECT count(*)::int FROM tickets"), [[3]]);
    close();
    await api("progress", { id: first, sql: "SELECT 1", note });
    await (await session(first)).run("CREATE TABLE restart_probe(i int)");
}
let server = launch();
try {
    await server.ready;
    await exercise();
    close();
    await server.stop();
    server = launch();
    await server.ready;
    assert(progressSchema.parse(await api("progress"))["anonymous-orders"]?.completed);
    const saved = progressSchema.parse(await api("progress"))[first];
    assert(saved?.completed && saved.sql === "SELECT 1" && saved.note === note);
    await (await session(first)).run("SELECT * FROM restart_probe");
    console.log("Restart passed");
} finally {
    close();
    await server.stop();
}
