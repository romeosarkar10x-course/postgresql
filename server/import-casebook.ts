import { DatabaseSync } from "node:sqlite";
import { join } from "node:path";
import type { Client, InStatement } from "@libsql/client";
import { Casebook, tursoClient } from "./state.ts";

const tables = {
    progress: "id,sql,note,lead,completed",
    assistance: "id,current,solved",
    conclusions: "id,conclusion",
    resets: "quest,seq",
    runs: "seq,quest,at,statement,snapshot",
};

// Import only into an empty destination. Keep the original file unchanged for rollback.
export async function importCasebook(path: string, target: Client) {
    const source = new DatabaseSync(path, { readOnly: true });
    try {
        source.exec("BEGIN");
        const tx = await target.transaction("write");
        try {
            let copied = 0;
            for (const [table, columns] of Object.entries(tables)) {
                if ((await tx.execute("SELECT 1 FROM " + table + " LIMIT 1")).rows.length)
                    throw Error("Destination casebook already contains data. Import cancelled.");
                if (!source.prepare("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?").get(table)) {
                    if (table === "progress" || table === "runs") throw Error("Invalid local casebook.");
                    continue;
                }
                const keys = columns.split(",");
                const sql = "INSERT INTO " + table + "(" + columns + ") VALUES(" + keys.map(() => "?").join(",") + ")";
                const chunk: InStatement[] = [];
                for (const row of source.prepare("SELECT " + columns + " FROM " + table).iterate()) {
                    chunk.push({ sql, args: keys.map((k) => row[k] ?? null) });
                    copied++;
                    if (chunk.length === 50) await tx.batch(chunk.splice(0));
                }
                if (chunk.length) await tx.batch(chunk);
            }
            await tx.commit();
            return copied;
        } finally {
            tx.close();
        }
    } finally {
        source.close();
    }
}

if (import.meta.main) {
    const client = tursoClient();
    if (!client) throw Error("Configure Turso before importing.");
    const dir = process.env.STATE_DIR ?? "/tmp/ledger-state";
    try {
        await Casebook.open(dir, client);
        const count = await importCasebook(join(dir, "casebook.sqlite3"), client);
        console.log("Imported", count, "casebook rows.");
    } finally {
        client.close();
    }
}
