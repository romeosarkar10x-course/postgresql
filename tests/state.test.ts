import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { createClient } from "@libsql/client";
import { Casebook, tursoClient } from "../server/state.ts";
import { importCasebook } from "../server/import-casebook.ts";

test("partial or insecure Turso settings cannot silently select local storage", () => {
    assert.equal(tursoClient("", ""), undefined);
    assert.throws(() => tursoClient("libsql://db.example", ""));
    assert.throws(() => tursoClient("", "token"));
    assert.throws(() => tursoClient("http://db.example", "token"));
    assert.throws(() => tursoClient("libsql://db.example?tls=0", "token"));
});
test("import preserves casebook data and rolls back if any destination table is populated", async (t) => {
    const dir = mkdtempSync(join(tmpdir(), "casebook-import-"));
    const source = await Casebook.open(dir);
    const book = await Casebook.open(dir, createClient({ url: "file::memory:" }));
    t.after(() => {
        source.db.close();
        book.db.close();
        rmSync(dir, { recursive: true, force: true });
    });
    const path = join(dir, "casebook.sqlite3");
    const id = "blocked-clerk";
    const sample = {
        sql: "SELECT 1",
        action: "run",
        session: "A",
        rows: [[1]],
        columns: ["n"],
        elapsed_ms: 1,
    } as const;
    await source.save(id, { sql: "SELECT 1", note: "memo", conclusion: "A", assisted: true }, true);
    for (let i = 0; i < 55; i++) await source.record(id, String(i), { ...sample, rows: [[i]], columns: ["n"] });
    await source.resetEvidence(id);
    assert.deepEqual(await source.evidence(id), []);
    assert.equal((await source.history(id)).length, 55);
    await source.record(id, "fresh", { ...sample, rows: [[1]], columns: ["n"] });
    assert.deepEqual(
        (await source.evidence(id)).map((r) => r.statement),
        ["fresh"],
    );
    await book.record(id, "existing", { ...sample, rows: [[1]], columns: ["n"] });
    await assert.rejects(importCasebook(path, book.db), /already contains/);
    assert.deepEqual(await book.progress(), {});
    await book.db.execute("DELETE FROM runs");
    assert.equal(await importCasebook(path, book.db), 60);
    assert.deepEqual(await book.progress(), await source.progress());
    assert.deepEqual(await book.history(id), await source.history(id));
    assert.deepEqual(await book.evidence(id), await source.evidence(id));
    await assert.rejects(importCasebook(path, book.db), /already contains/);
});
