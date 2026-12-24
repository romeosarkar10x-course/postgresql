import { test } from "node:test";
import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Casebook } from "../server/state.ts";
import { inspect } from "../server/sql.ts";
import { value } from "../server/database.ts";
import { investigation } from "../server/grading.ts";
import { historySchema, questsSchema } from "../shared/contracts.ts";

test("update a Python casebook in place and retain the newest 200 observations", (t) => {
    const dir = mkdtempSync(join(tmpdir(), "legacy-"));
    const db = new DatabaseSync(join(dir, "casebook.sqlite3"));
    db.exec(readFileSync("tests/fixtures/legacy.sql", "utf8"));
    db.close();
    const book = new Casebook(dir);
    t.after(() => {
        book.db.close();
        rmSync(dir, { recursive: true });
    });
    const id = "second-port";
    const previous = historySchema.parse(book.history(id))[0]!;
    assert.equal(previous.plan?.Plan["Node Type"], "Result");
    assert.equal(book.evidence(id)[0]?.explained, inspect("explain select 1;")[0]?.explained);
    book.save(id, { note: "new" });
    assert.deepEqual(book.progress()[id], {
        id,
        sql: "SELECT 1;",
        note: "new",
        lead: "orders",
        completed: true,
    });
    for (let n = 0; n < 201; n++)
        book.record(id, String(n), {
            sql: String(n),
            action: "run",
            session: "B",
            rows: [],
            columns: [],
            elapsed_ms: 0,
        });
    assert.equal(book.history(id).length, 200);
    assert.equal(book.history(id)[0].sql, "200");
    assert.equal(book.evidence(id)[0]?.statement, "1");
});
test("parse the whole script before execution and preserve Unicode SQL", () => {
    assert.deepEqual(
        inspect("SELECT 'é;'; SELECT $$;$$;", true).map((s) => s.sql),
        ["SELECT 'é;'", "SELECT $$;$$"],
    );
    for (const sql of [
        "SELECT 1; SET ROLE postgres",
        "RESET ALL",
        "SET search_path=public",
        "COPY orders TO STDOUT",
        "EXPLAIN CREATE TABLE copy AS SELECT 1",
    ])
        assert.throws(() => inspect(sql, true));
    assert.throws(() => inspect("SELECT 1; SELECT 2"));
    assert.equal(inspect("EXPLAIN (FORMAT JSON) select 1")[0]?.explained, inspect(" SELECT 1;")[0]?.statement);
});
test("numeric precision, JSON keys, array order, timestamps and NULL", () => {
    assert.deepEqual(value("100.000", 1700), value("1e2", 701));
    assert.notDeepEqual(value("9007199254740993", 20), value("9007199254740992", 20));
    assert.deepEqual(value('{"a":1.0,"b":null}', 114), value('{"b":null,"a":1}', 3802));
    assert.notDeepEqual(value("[9007199254740993]", 114), value("[9007199254740992]", 114));
    assert.deepEqual(value("{1.00,NULL,2}", 1231), value("{1,NULL,2}", 1007));
    assert.notDeepEqual(value("{1,2}", 1007), value("{2,1}", 1007));
    assert.notDeepEqual(value("2020-01-01 00:00:00.000001", 1114), value("2020-01-01 00:00:00", 1114));
    assert.notDeepEqual(value(null, 25), value("NULL", 25));
});
test("missing, reordered and failed observations cannot satisfy investigation checkpoints", () => {
    const q = questsSchema
        .parse(JSON.parse(readFileSync("content/quests.json", "utf8")))
        .find((q) => q.id === "blocked-clerk")!;
    const rows = q.walkthrough.map((step) => ({
        statement: inspect(step.sql)[0]!.statement,
        session: step.session,
        error: step.expectedError ?? null,
        explained: null,
    }));
    const note = "A holds the row lock until commit.";
    assert.equal(investigation(q, rows, note), null);
    assert(investigation(q, [], note));
    assert(investigation(q, [...rows].reverse(), note));
    assert(
        investigation(
            q,
            rows.map((r) => ({ ...r, error: null })),
            note,
        ),
    );
    assert(
        investigation(
            q,
            rows.map((r) => ({ ...r, session: "A" })),
            note,
        ),
    );
});
