import { migration } from "./migration.ts";
import { gradeProgram } from "./programs.ts";
import { gradeChange } from "./changes.ts";
import { loadCourse } from "./course.ts";
import { createServer, type IncomingMessage } from "node:http";
import { readFile } from "node:fs/promises";
import { extname } from "node:path";
import { randomUUID } from "node:crypto";
import { attachWebSocket } from "@uidex-kit/transport-ws/node";
import { bodySchema, type Session } from "../shared/contracts.ts";
import { LabError } from "./sql.ts";
import { setup, prepare, lab, serverVersion } from "./database.ts";
import { Casebook, tursoClient } from "./state.ts";
import { peer } from "./peer.ts";

const quests = loadCourse();
const remote = tursoClient();
const book = await Casebook.open(process.env.STATE_DIR ?? "/tmp/ledger-state", remote);
type Peer = ReturnType<typeof peer>;
const labs = new Map(
    quests.map((q) => [
        q.id,
        {
            q,
            lab: lab(q.id, q.dataset),
            slots: new Map<Session, Peer>(),
            gate: Promise.resolve(),
        },
    ]),
);
const tokens = new Map<string, Peer>();
await setup();
const localHost = /^(localhost|127\.0\.0\.1|\[::1\])(:\d{1,5})?$/;
function allowed(req: IncomingMessage) {
    const { host, origin } = req.headers;
    return !!host && localHost.test(host) && origin === "http://" + host;
}
async function post(path: string, req: IncomingMessage) {
    const chunks: Buffer[] = [];
    let length = 0;
    for await (const chunk of req) {
        length += chunk.length;
        if (length > 300000) throw new LabError("Body too large.");
        chunks.push(chunk);
    }
    const input: unknown = JSON.parse(Buffer.concat(chunks).toString());
    if (path.startsWith("/api/lab/")) {
        const result = await migration(path, input);
        if (path === "/api/lab/verify" && result.running && result.passed && !result.error)
            await book.save("migrate-shop", result.retest ? { assisted: false } : {}, true);
        return result;
    }
    const body = bodySchema.parse(input);
    const { id, session, scale, generation } = body;
    const ws = labs.get(id);
    if (!ws) throw new LabError("Choose a quest.");
    if (path === "/api/progress") {
        await book.save(id, body);
        return { ok: true };
    }
    if (ws.q.mode === "lab") throw new LabError("Use the migration lab controls.");
    if (ws.q.mode === "program") {
        if (path !== "/api/program" || !body.sql?.trim()) throw new LabError("Submit your SQL script.");
        const sql = body.sql;
        const work = ws.gate.then(() => gradeProgram(id, sql));
        ws.gate = work.then(
            () => {},
            () => {},
        );
        const problem = await work;
        await book.save(id, body, !problem);
        return { passed: !problem, feedback: problem ?? "All checks passed. " + ws.q.review };
    }
    if (ws.q.mode === "matching") {
        const choices = ws.q.choices!;
        let answers: unknown;
        try {
            answers = JSON.parse(body.sql ?? "");
        } catch {
            throw new LabError("Complete the matching exercise.");
        }
        if (
            path !== "/api/matching" ||
            !Array.isArray(answers) ||
            answers.length !== choices.length ||
            new Set(answers).size !== choices.length ||
            answers.some((a) => !choices.includes(a))
        )
            throw new LabError("Use each option exactly once.");
        const expected: string[] = JSON.parse(ws.q.solution);
        const wrong = ws.q.prompts!.filter((_, i) => answers[i] !== expected[i]);
        const passed = !wrong.length;
        await book.save(id, body, passed);
        return {
            passed,
            feedback: passed ? "All pairs correct.\n" + ws.q.review : "Revisit these pairs: " + wrong.join(" · "),
        };
    }
    if (ws.q.mode === "decision") {
        const answer = body.sql;
        if (path !== "/api/decision" || !answer || !ws.q.choices?.includes(answer))
            throw new LabError("Choose one of the listed responses.");
        const passed = answer === ws.q.solution;
        await book.save(id, body, passed);
        return { passed, feedback: passed ? "Correct. " + ws.q.review : ws.q.corrections![answer] };
    }
    if (path === "/api/reset" || path === "/api/token") {
        const work = ws.gate.then(async () => {
            const reset = path === "/api/reset";
            const old = reset ? [...ws.slots.values()] : [ws.slots.get(session)];
            for (const [token, p] of tokens) if (old.includes(p)) tokens.delete(token);
            if (reset) ws.slots.clear();
            else ws.slots.delete(session);
            await Promise.all(old.map((p) => p?.close()));
            await prepare(ws.lab, reset ? scale : undefined);
            if (reset && ws.q.mode === "investigation") await book.resetEvidence(id);
            if (reset) return { ok: true, scale };
            const p = peer(ws.q, session, ws.lab, book);
            ws.slots.set(session, p);
            const token = randomUUID();
            tokens.set(token, p);
            setTimeout(() => tokens.delete(token), 15000).unref();
            return { token, generation: p.generation };
        });
        ws.gate = work.then(
            () => {},
            () => {},
        );
        return work;
    }
    const p = ws.slots.get(session);
    if (!p || p.generation !== generation) throw new LabError("Session expired. Reconnect to the lab.");
    if (path === "/api/change" && ws.q.mode === "change" && body.sql) {
        const started = performance.now();
        const problem = await gradeChange(ws.q, body.sql);
        if (ws.slots.get(session) !== p) throw new LabError("Session changed during grading.");
        await book.record(id, body.sql, {
            session,
            sql: body.sql,
            action: "submit",
            elapsed_ms: performance.now() - started,
            columns: ["Assessment"],
            rows: [[problem ?? "Passed"]],
        });
        if (!problem) await book.save(id, {}, true);
        return { passed: !problem, feedback: problem ?? "Signed off. The isolated database passed the change checks." };
    }
    if (path === "/api/action" && body.action && body.sql)
        return p.start(body.action, body.sql, body.note ?? "", body.conclusion);
    if (path === "/api/finish" && body.actionId) return p.finish(body.actionId);
    throw new LabError("Invalid action.");
}
const mime: Record<string, string> = {
    ".html": "text/html",
    ".js": "text/javascript",
    ".css": "text/css",
    ".svg": "image/svg+xml",
    ".webp": "image/webp",
    ".woff2": "font/woff2",
};
const server = createServer(async (req, res) => {
    function send(status: number, data: unknown) {
        res.writeHead(status, {
            "Content-Type": "application/json",
            "Cache-Control": "no-store",
        }).end(JSON.stringify(data));
    }
    try {
        const url = new URL(req.url ?? "/", "http://localhost");
        const path = url.pathname;
        if (!localHost.test(req.headers.host ?? "") || ((req.method !== "GET" || req.headers.origin) && !allowed(req)))
            return send(403, { error: "Use the same local origin." });
        if (req.method === "POST") {
            if (req.headers["content-type"]?.split(";")[0] !== "application/json")
                return send(415, { error: "Send JSON." });
            if (Number(req.headers["content-length"]) > 300000) return send(413, { error: "Request too large." });
            return send(200, await post(path, req));
        }
        if (path === "/api/health") return send(200, { ok: true, casebook: remote ? "turso" : "local" });
        if (path === "/api/quests") return send(200, quests);
        if (path === "/api/recorded-quests") return send(200, await book.recordedQuests());
        if (path === "/api/progress") return send(200, await book.progress());
        const id = url.searchParams.get("id") ?? quests[0]!.id;
        const ws = labs.get(id);
        if (path === "/api/attempt" && ws) {
            await ws.gate;
            const version = await serverVersion(ws.q.mode === "program").catch(() => null);
            return send(200, { version, scale: ws.lab.scale, cursor: await book.latestRun(id) });
        }
        if (path === "/api/history" && ws) {
            const after = Number(url.searchParams.get("after"));
            if (!Number.isSafeInteger(after) || after < 0) throw new LabError("Invalid run number.");
            return send(200, await book.history(id, after));
        }
        const file = path === "/" ? "/index.html" : path;
        const type = mime[extname(file)];
        if (type && /^\/(assets\/)?[\w.-]+$/.test(file)) {
            const data = await readFile("dist" + file).catch(() => null);
            if (data) {
                res.writeHead(200, { "Content-Type": type }).end(data);
                return;
            }
        }
        send(404, { error: "Unknown resource." });
    } catch (e) {
        if (e instanceof LabError) return send(400, { error: e.message });
        if (e instanceof SyntaxError || (e instanceof Error && e.name === "ZodError"))
            return send(400, { error: "Invalid request." });
        console.error("Workshop request failed", e instanceof Error ? e.name : "unknown");
        send(500, {
            error: "Could not complete the lab operation. Check the SQL and database connection.",
        });
    }
});
const detach = attachWebSocket(server, allowed, (token) => {
    const p = tokens.get(token);
    tokens.delete(token);
    if (p) return new Map([["ledger", p.profile]]);
});
server.listen(Number(process.env.PORT ?? 8000), process.env.HOST ?? "127.0.0.1", () => console.log("Workshop ready"));
async function shutdown() {
    detach();
    server.close();
    await Promise.all(
        [...labs.values()].map(async (ws) => {
            await ws.gate;
            await Promise.all([...ws.slots.values()].map((p) => p.close()));
        }),
    );
    book.db.close();
}
process.once("SIGTERM", shutdown);
process.once("SIGINT", shutdown);
