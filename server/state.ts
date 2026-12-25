import { createClient, type Client, type InStatement } from "@libsql/client";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { snapshotSchema, type bodySchema } from "../shared/contracts.ts";
import type { z } from "zod";

export function tursoClient(url = process.env.TURSO_DATABASE_URL, authToken = process.env.TURSO_AUTH_TOKEN) {
    if (!url && !authToken) return;
    if (!url || !authToken || !/^(libsql|https):\/\//.test(url) || new URL(url).search)
        throw Error("Set both TURSO_DATABASE_URL (libsql or https) and TURSO_AUTH_TOKEN.");
    return createClient({ url, authToken });
}

export class Casebook {
    readonly db: Client;
    private constructor(db: Client) {
        this.db = db;
    }
    static async open(dir: string, remote?: Client) {
        if (!remote) mkdirSync(dir, { recursive: true });
        const db = remote ?? createClient({ url: pathToFileURL(join(dir, "casebook.sqlite3")).href });
        try {
            if (!remote) await db.execute("PRAGMA journal_mode=WAL");
            await db.batch(
                [
                    "CREATE TABLE IF NOT EXISTS progress(id TEXT PRIMARY KEY, sql TEXT DEFAULT '', note TEXT DEFAULT '', lead TEXT DEFAULT '', completed INTEGER DEFAULT 0)",
                    "CREATE TABLE IF NOT EXISTS conclusions(id TEXT PRIMARY KEY, conclusion TEXT NOT NULL)",
                    "CREATE TABLE IF NOT EXISTS assistance(id TEXT PRIMARY KEY, current INTEGER, solved INTEGER)",
                    "CREATE TABLE IF NOT EXISTS runs(seq INTEGER PRIMARY KEY, quest TEXT NOT NULL, at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),statement TEXT NOT NULL, snapshot TEXT NOT NULL)",
                    "CREATE TABLE IF NOT EXISTS resets(quest TEXT PRIMARY KEY, seq INTEGER NOT NULL)",
                    "CREATE INDEX IF NOT EXISTS runs_by_quest ON runs(quest, seq)",
                ],
                "write",
            );
            return new Casebook(db);
        } catch {
            db.close();
            throw Error("Cannot initialize the course casebook. Check database access and credentials.");
        }
    }
    async save(id: string, fields: Partial<z.infer<typeof bodySchema>>, completed = false) {
        const writes: InStatement[] = [];
        if (fields.conclusion !== undefined)
            writes.push({
                sql: "INSERT INTO conclusions(id,conclusion) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET conclusion=excluded.conclusion",
                args: [id, fields.conclusion],
            });
        if (fields.assisted !== undefined)
            writes.push({
                sql: "INSERT INTO assistance(id,current) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET current=excluded.current",
                args: [id, +fields.assisted],
            });
        if (completed) writes.push({ sql: "UPDATE assistance SET solved=current WHERE id=?", args: [id] });
        const draft = [fields.sql ?? null, fields.note ?? null, fields.lead ?? null];
        writes.push({
            sql: `INSERT INTO progress(id,sql,note,lead,completed) VALUES (?,coalesce(?,''),coalesce(?,''),coalesce(?,''),?)
 ON CONFLICT(id) DO UPDATE SET sql=coalesce(?,sql),note=coalesce(?,note),lead=coalesce(?,lead),completed=max(completed,excluded.completed)`,
            args: [id, ...draft, +completed, ...draft],
        });
        await this.db.batch(writes, "write");
    }
    async progress() {
        const { rows } = await this.db.execute(
            "SELECT * FROM progress LEFT JOIN assistance USING(id) LEFT JOIN conclusions USING(id)",
        );
        return Object.fromEntries(
            rows.map((r) => [
                String(r.id),
                {
                    id: r.id,
                    sql: r.sql,
                    note: r.note,
                    lead: r.lead,
                    completed: !!r.completed,
                    ...(r.conclusion !== null && { conclusion: r.conclusion }),
                    ...(r.current !== null && { assisted: !!r.current }),
                    ...(r.solved !== null && { assistedSolve: !!r.solved }),
                },
            ]),
        );
    }
    async record(id: string, statement: string, snapshot: z.infer<typeof snapshotSchema>) {
        await this.db.batch(
            [
                {
                    sql: "INSERT INTO runs(quest,statement,snapshot) VALUES (?,?,?)",
                    args: [id, statement, JSON.stringify(snapshot)],
                },
                {
                    sql: "DELETE FROM runs WHERE quest=? AND seq < (SELECT seq FROM runs WHERE quest=? ORDER BY seq DESC LIMIT 1 OFFSET 199)",
                    args: [id, id],
                },
            ],
            "write",
        );
    }
    async recordedQuests() {
        const { rows } = await this.db.execute("SELECT DISTINCT quest FROM runs");
        return rows.map((row) => String(row.quest));
    }
    async latestRun(id: string) {
        const result = await this.db.execute({
            sql: "SELECT coalesce(max(seq),0) AS cursor FROM runs WHERE quest=?",
            args: [id],
        });
        return Number(result.rows[0]!.cursor);
    }
    async history(id: string, after = 0) {
        const { rows } = await this.db.execute({
            sql: "SELECT at,snapshot FROM runs WHERE quest=? AND seq>? ORDER BY seq DESC",
            args: [id, after],
        });
        return rows.map((r) => ({ ...JSON.parse(String(r.snapshot)), at: r.at }));
    }
    async resetEvidence(id: string) {
        // Keep the history available for comparison without grading across fixture resets.
        await this.db.execute({
            sql: "INSERT OR REPLACE INTO resets SELECT ?, coalesce(max(seq),0) FROM runs WHERE quest=?",
            args: [id, id],
        });
    }
    async evidence(id: string) {
        const { rows } = await this.db.execute({
            sql: "SELECT statement,snapshot FROM runs WHERE quest=? AND seq > coalesce((SELECT seq FROM resets WHERE quest=?),0) ORDER BY seq",
            args: [id, id],
        });
        return rows.map((row) => ({
            ...snapshotSchema.parse(JSON.parse(String(row.snapshot))),
            statement: String(row.statement),
        }));
    }
}
