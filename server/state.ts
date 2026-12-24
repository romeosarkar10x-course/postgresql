import { DatabaseSync } from "node:sqlite";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { evidenceSchema, snapshotSchema, type bodySchema } from "../shared/contracts.ts";
import type { z } from "zod";
export class Casebook {
    readonly db: DatabaseSync;
    constructor(dir: string) {
        mkdirSync(dir, { recursive: true });
        this.db = new DatabaseSync(join(dir, "casebook.sqlite3"));
        this.db.exec(`
                PRAGMA journal_mode=WAL;
                CREATE TABLE IF NOT EXISTS progress(
                    id TEXT PRIMARY KEY, sql TEXT DEFAULT '', note TEXT DEFAULT '',
                    lead TEXT DEFAULT '', completed INTEGER DEFAULT 0
                );
                CREATE TABLE IF NOT EXISTS conclusions(id TEXT PRIMARY KEY, conclusion TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS assistance(id TEXT PRIMARY KEY, current INTEGER, solved INTEGER);
                CREATE TABLE IF NOT EXISTS runs(
                    seq INTEGER PRIMARY KEY, quest TEXT NOT NULL,
                    at TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
                    statement TEXT NOT NULL, snapshot TEXT NOT NULL
                );
                CREATE INDEX IF NOT EXISTS runs_by_quest ON runs(quest, seq);
            `);
    }
    save(id: string, fields: Partial<z.infer<typeof bodySchema>>, completed = false) {
        if (fields.conclusion !== undefined)
            this.db
                .prepare(
                    "INSERT INTO conclusions(id,conclusion) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET conclusion=excluded.conclusion",
                )
                .run(id, fields.conclusion);
        if (fields.assisted !== undefined)
            this.db
                .prepare(
                    "INSERT INTO assistance(id,current) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET current=excluded.current",
                )
                .run(id, +fields.assisted);
        if (completed) this.db.prepare("UPDATE assistance SET solved=current WHERE id=?").run(id);
        this.db
            .prepare(
                `INSERT INTO progress(id,sql,note,lead,completed) VALUES (?,coalesce(?,''),coalesce(?,''),coalesce(?,''),?)
 ON CONFLICT(id) DO UPDATE SET sql=coalesce(?,sql),note=coalesce(?,note),lead=coalesce(?,lead),completed=max(completed,excluded.completed)`,
            )
            .run(
                id,
                fields.sql ?? null,
                fields.note ?? null,
                fields.lead ?? null,
                +completed,
                fields.sql ?? null,
                fields.note ?? null,
                fields.lead ?? null,
            );
    }
    progress() {
        return Object.fromEntries(
            this.db
                .prepare("SELECT * FROM progress LEFT JOIN assistance USING(id) LEFT JOIN conclusions USING(id)")
                .all()
                .map(({ current, solved, conclusion, ...r }) => [
                    r.id,
                    {
                        ...r,
                        completed: !!r.completed,
                        ...(conclusion !== null && { conclusion }),
                        ...(current !== null && { assisted: !!current }),
                        ...(solved !== null && { assistedSolve: !!solved }),
                    },
                ]),
        );
    }
    record(id: string, statement: string, snapshot: z.infer<typeof snapshotSchema>) {
        this.db
            .prepare("INSERT INTO runs(quest,statement,snapshot) VALUES (?,?,?)")
            .run(id, statement, JSON.stringify(snapshot));
        this.db
            .prepare(
                "DELETE FROM runs WHERE quest=? AND seq < (SELECT seq FROM runs WHERE quest=? ORDER BY seq DESC LIMIT 1 OFFSET 199)",
            )
            .run(id, id);
    }
    history(id: string) {
        return this.db
            .prepare("SELECT at,snapshot FROM runs WHERE quest=? ORDER BY seq DESC")
            .all(id)
            .map((r) => ({ ...JSON.parse(String(r.snapshot)), at: r.at }));
    }
    evidence(id: string) {
        return evidenceSchema
            .array()
            .parse(
                this.db
                    .prepare(
                        `SELECT statement,CASE WHEN json_extract(snapshot,'$.action')='run' AND json_type(snapshot,'$.rows[0][0]') IN ('text','integer','real') THEN json_extract(snapshot,'$.rows[0][0]') END observed,json_extract(snapshot,'$.session') session,json_extract(snapshot,'$.error') error,json_extract(snapshot,'$.explained') explained FROM runs WHERE quest=? ORDER BY seq`,
                    )
                    .all(id),
            );
    }
}
