import { validateProgram, readProgram } from "../server/programs.ts";
import JSON5 from "json5";
import { loadCourse } from "../server/course.ts";
import { test } from "node:test";
import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import { globSync, mkdtempSync, readFileSync, rmSync, writeFileSync, mkdirSync, copyFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Casebook } from "../server/state.ts";
import { inspect } from "../server/sql.ts";
import { value } from "../server/database.ts";
import { observation } from "../server/observations.ts";
import { investigation } from "../server/grading.ts";
import { historySchema, progressSchema } from "../shared/contracts.ts";

test("the course index includes every topic exactly once", () => {
    const index: { track: string; set?: string; include?: string[] }[] = JSON5.parse(
        readFileSync("content/course.json5", "utf8"),
    );
    const paths = index.flatMap(({ track, set, include }) =>
        set ? ["sets/" + set + ".json5"] : include!.map((id) => join(track.toLowerCase(), id + ".json5")),
    );
    const quests = loadCourse();
    assert.equal(new Set(quests.map((q) => q.id)).size, quests.length);
    assert.deepEqual(paths.sort(), globSync("*/*.json5", { cwd: "content" }).sort());
});

test("each practice area meets its exercise budget", () => {
    const targets = {
        Fundamentals: 40,
        Joins: 40,
        Analytics: 45,
        Advanced: 30,
        Types: 45,
        Modeling: 30,
        Writes: 30,
        "Server programming": 30,
        Plans: 35,
        Transactions: 25,
        Operations: 30,
        Mixed: 30,
    };
    const quests = loadCourse();
    for (const [area, minimum] of Object.entries(targets))
        assert(quests.filter((q) => q.area === area).length >= minimum, area);
    const mixed = quests.filter((q) => q.area === "Mixed" && q.difficulty === "Transfer");
    assert(mixed.filter((q) => q.starter).length >= 6);
    assert(mixed.some((q) => q.dataset === "ticketing" && !q.starter));
    assert(mixed.some((q) => q.dataset === "market" && !q.starter));
});

test("reports offer executable queries with hints and ordered results", () => {
    const quests = loadCourse();
    for (const q of quests.filter((q) => q.track === "Reports")) {
        assert.equal(q.mode, "result", q.id);
        assert.equal(q.ordered, true, q.id);
        assert.equal(q.hints.length, 2, q.id);
        assert.equal(inspect(q.solution)[0]?.kind, "SelectStmt", q.id);
    }
});

test("course includes preserve order and identify duplicate or missing topics", (t) => {
    const root = mkdtempSync(join(tmpdir(), "course-"));
    t.after(() => rmSync(root, { recursive: true, force: true }));
    mkdirSync(join(root, "campaign"));
    for (const id of ["one", "two"])
        copyFileSync("content/campaign/blocked-clerk.json5", join(root, "campaign", id + ".json5"));
    const index = (...ids: string[]) =>
        writeFileSync(
            join(root, "course.json5"),
            `[{ track: 'Campaign', act: 'Test', include: ${JSON.stringify(ids)}, }]`,
        );
    index("two", "one");
    const quests = loadCourse(root);
    assert.deepEqual(
        quests.map((q) => q.id),
        ["two", "one"],
    );
    assert.deepEqual(quests[0]?.walkthrough[0], { session: "A", action: "run", sql: "BEGIN;" });
    index("one", "one");
    assert.throws(() => loadCourse(root), /Duplicate quest ID.*one/);
    index("missing");
    assert.throws(() => loadCourse(root), /missing\.json5/);
});

test("update a Python casebook in place and retain the newest 200 observations", async (t) => {
    const dir = mkdtempSync(join(tmpdir(), "legacy-"));
    const db = new DatabaseSync(join(dir, "casebook.sqlite3"));
    db.exec(readFileSync("tests/fixtures/legacy.sql", "utf8"));
    db.close();
    const book = await Casebook.open(dir);
    t.after(() => {
        book.db.close();
        rmSync(dir, { recursive: true });
    });
    const id = "second-port";
    const previous = historySchema.parse(await book.history(id))[0]!;
    assert.equal(previous.plan?.Plan["Node Type"], "Result");
    assert.equal((await book.evidence(id))[0]?.explained, inspect("explain select 1;")[0]?.explained);
    await book.save(id, { note: "new" });
    assert.deepEqual((await book.progress())[id], {
        id,
        sql: "SELECT 1;",
        note: "new",
        lead: "orders",
        completed: true,
    });
    for (let n = 0; n < 201; n++)
        await book.record(id, String(n), {
            sql: String(n),
            action: "run",
            session: "B",
            rows: [],
            columns: [],
            elapsed_ms: 0,
        });
    assert.equal((await book.history(id)).length, 200);
    assert.equal((await book.history(id))[0].sql, "200");
    assert.equal((await book.evidence(id))[0]?.statement, "1");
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
test("planner desk compares actual counts across both text plan formats", () => {
    const check = (counts: string[]) =>
        observation(
            "planner-desk",
            [],
            counts.map((count) => ({
                statement: "EXPLAIN ANALYZE EXECUTE stall_lookup(1)",
                session: "A",
                rows: [[`Seq Scan (cost=0.00..1.00 rows=50 width=4) (actual time=0.01..0.02 rows=${count} loops=1)`]],
                columns: ["QUERY PLAN"],
                sql: "",
                elapsed_ms: 1,
                action: "run",
                explained: null,
            })),
        );
    assert.equal(check(["", "", "12", "2", "", "12", "2"]), null);
    assert.equal(check(["", "", "12.00", "2.00", "", "12.00", "2.00"]), null);
    assert.match(check(["", "", "12.00", "2.00", "", "12.00", "2.50"])!, /actual counts/);
    assert.match(check(["", "", "2.00", "2.00", "", "2.00", "2.00"])!, /actual counts/);
});
test("missing, reordered and failed observations cannot satisfy investigation checkpoints", () => {
    const q = loadCourse().find((q) => q.id === "blocked-clerk")!;
    const rows = q.walkthrough.map((step) => ({
        statement: inspect(step.sql)[0]!.statement,
        session: step.session,
        error: step.expectedError,
        rows: [[1]],
        columns: ["id"],
        sql: step.sql,
        elapsed_ms: 1,
        action: step.action,
        explained: null,
    }));
    const note = "A holds the row lock until commit.";
    const prompt = q.conclusion!;
    const answer = prompt.choices[prompt.answer]!;
    assert.match(investigation(q, rows, note)!, /choose a conclusion/);
    assert.match(investigation(q, rows, note, "not an option")!, /choose a conclusion/);
    for (const choice of prompt.choices.filter((choice) => choice !== answer))
        assert.equal(investigation(q, rows, note, choice), "Revisit your conclusion in Notes. " + prompt.hint);
    assert.match(investigation(q, rows, "short", answer)!, /20 characters/);
    assert.equal(investigation(q, rows, note, answer), null);
    const retry = rows.at(-1)!;
    const wrongRetry = [...rows, { ...retry, rows: [[2]] }];
    assert.match(investigation(q, wrongRetry, note, answer)!, /Observed outcome/);
    assert.equal(investigation(q, [...wrongRetry, retry], note, answer), null);
    assert(investigation(q, [], note, answer));
    assert(investigation(q, [...rows].reverse(), note, answer));
    assert(
        investigation(
            q,
            rows.map((r) => ({ ...r, error: undefined })),
            note,
            answer,
        ),
    );
    assert(
        investigation(
            q,
            rows.map((r) => ({ ...r, session: "A" })),
            note,
            answer,
        ),
    );
});

test("all investigations assess a conclusion or measured snapshot counts", () => {
    for (const q of loadCourse().filter((quest) => quest.mode === "investigation")) {
        if (q.id === "two-counts") assert.equal(q.conclusion, undefined);
        else assert(q.conclusion?.choices[q.conclusion.answer], q.id);
    }
});

test("conclusions survive autosaves and reopening an existing casebook", async (t) => {
    const dir = mkdtempSync(join(tmpdir(), "conclusion-"));
    const id = "blocked-clerk";
    const book = await Casebook.open(dir);
    await book.save(id, { note: "Keep this note", sql: "SELECT 1", lead: "Keep this lead" }, true);
    await book.save(id, { conclusion: "Selected response" });
    await book.save(id, { sql: "SELECT 2" });
    book.db.close();
    const reopened = await Casebook.open(dir);
    t.after(() => {
        reopened.db.close();
        rmSync(dir, { recursive: true, force: true });
    });
    const saved = progressSchema.parse(await reopened.progress())[id]!;
    assert.deepEqual(saved, {
        sql: "SELECT 2",
        note: "Keep this note",
        lead: "Keep this lead",
        completed: true,
        conclusion: "Selected response",
    });
    await reopened.save(id, { conclusion: "" });
    assert.equal((await reopened.progress())[id]?.conclusion, "");
    assert.equal((await reopened.progress())[id]?.completed, true);
});

test("practice paths point to playable prerequisites and independent drills start blank", () => {
    const quests = loadCourse();
    for (const q of quests) {
        for (const id of q.prerequisites)
            assert(
                quests.some((item) => item.id === id && item.area === q.area),
                q.id,
            );
        if (q.track === "Drills" && ["Independent", "Transfer"].includes(q.difficulty))
            assert.equal(q.starter, "", q.id);
        assert.equal(q.dataset === "stock", q.mode === "change", q.id);
    }
});
test("assisted completion survives a blank retry until the independent solve", async (t) => {
    const dir = mkdtempSync(join(tmpdir(), "assisted-"));
    const book = await Casebook.open(dir);
    t.after(() => {
        book.db.close();
        rmSync(dir, { recursive: true, force: true });
    });
    const id = "anonymous-orders";
    await book.save(id, { assisted: true, note: "Compare counts" }, true);
    await book.save(id, { assisted: false, sql: "" });
    assert.equal((await book.progress())[id]?.assistedSolve, true);
    await book.save(id, {}, true);
    assert.equal((await book.progress())[id]?.assistedSolve, false);
    assert.equal((await book.progress())[id]?.note, "Compare counts");
});

test("server programming keeps choice, matching and executable practice separate", () => {
    const quests = loadCourse().filter((q) => q.area === "Server programming");
    assert(quests.filter((q) => q.mode === "decision").length >= 30);
    assert(quests.filter((q) => q.mode === "matching").length >= 8);
    const programs = quests.filter((q) => q.mode === "program");
    assert(programs.length >= 30);
    for (const q of programs) {
        assert(!("checks" in q));
        assert(readProgram("content", q.id).checks.length >= 3);
        assert.doesNotThrow(() => validateProgram(q.solution), q.id);
        assert.throws(() => inspect(q.solution, true), q.id);
    }
    for (const sql of [
        "SELECT 1",
        "DROP SCHEMA counter CASCADE",
        "CREATE ROLE clerk",
        "GRANT ALL ON orders TO PUBLIC",
        "DO $$ BEGIN END $$",
        "BEGIN; COMMIT;",
    ])
        assert.throws(() => validateProgram(sql));
});

test("every skill offers matching and the four expanded areas run SQL", () => {
    const quests = loadCourse();
    for (const area of new Set(quests.map((q) => q.area)))
        assert(
            quests.some((q) => q.area === area && q.mode === "matching"),
            area,
        );
    for (const [area, min] of Object.entries({ Modeling: 12, Plans: 11, Transactions: 8, Operations: 8 })) {
        const labs = quests.filter((q) => q.area === area && q.mode === "program");
        assert(labs.length >= min, area);
        for (const q of labs) {
            const lab = readProgram("content", q.id);
            assert.equal(lab.kind, area.toLowerCase());
            assert.doesNotThrow(() => validateProgram(q.solution, lab.kind), q.id);
            assert(!("checks" in q));
            assert.throws(() => validateProgram("CREATE ROLE owner", lab.kind));
        }
    }
    assert.equal(quests.filter((q) => q.dataset === "transfer" && q.area === "Mixed").length, 10);
});

test("every skill links focused practice to a repair, a blank challenge and a different retest", () => {
    const quests = loadCourse();
    const byId = new Map(quests.map((q) => [q.id, q]));
    const covered = new Set<string>();
    for (const transfer of quests.filter((q) => q.difficulty === "Transfer" && q.prerequisites.length)) {
        const independent = byId.get(transfer.prerequisites[0]!)!;
        const debug = byId.get(independent.prerequisites[0]!)!;
        const focused = byId.get(debug.prerequisites[0]!)!;
        assert.equal(focused.difficulty, "Focused");
        assert(focused.lesson[0]?.length);
        assert.equal(debug.difficulty, "Debug");
        assert(debug.starter && debug.starter !== debug.solution);
        assert.equal(independent.difficulty, "Independent");
        assert.equal(independent.starter, "");
        assert.equal(transfer.starter, "");
        if (transfer.mode === "program") {
            assert(transfer.setup && transfer.setup !== independent.setup);
            validateProgram(transfer.solution, readProgram("content", transfer.id).kind);
        } else assert.notEqual(independent.dataset, transfer.dataset);
        if (debug.mode === "program") validateProgram(debug.starter, readProgram("content", debug.id).kind);
        covered.add(transfer.area);
    }
    assert.deepEqual(covered, new Set(quests.map((q) => q.area)));
});

test("each MariaDB migration pair includes a runnable repair and a fresh retest", () => {
    const tasks = loadCourse().filter((q) => q.act.startsWith("MariaDB migration"));
    for (const area of ["Fundamentals", "Joins", "Analytics", "Advanced", "Types"]) {
        const pair = tasks.filter((q) => q.area === area);
        const debug = pair.find((q) => q.difficulty === "Debug")!;
        const retest = pair.find((q) => q.difficulty === "Transfer")!;
        assert(debug && retest, area);
        assert.equal(inspect(debug.starter)[0]?.kind, "SelectStmt");
        assert.notEqual(debug.starter, debug.solution);
        assert.equal(retest.starter, "");
        assert.notEqual(debug.dataset, retest.dataset);
        for (const q of pair) assert.match(q.task + " " + q.review, /MariaDB/i, q.id);
    }
});
