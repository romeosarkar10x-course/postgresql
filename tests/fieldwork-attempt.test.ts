import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test, type TestContext } from "node:test";
import { objectives } from "../fieldwork/attempt.ts";

function journal(t: TestContext) {
    const dir = mkdtempSync(join(tmpdir(), "fieldwork-"));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    const path = (name: string) => join(dir, name);
    function run(args: string[], answers: string[] = [], status = 0) {
        const result = spawnSync(process.execPath, [import.meta.dirname + "/../fieldwork/attempt.ts", ...args], {
            cwd: dir,
            encoding: "utf8",
            input: answers.join("\n") + "\n",
        });
        if (result.error) throw result.error;
        assert.equal(result.status, status, result.stderr);
        assert.doesNotMatch(result.stderr + result.stdout, /LEAK/);
        return result.stderr + result.stdout;
    }
    return { run, path, read: (name: string) => JSON.parse(readFileSync(path(name), "utf8")) };
}

const setup = ["17.12", "first round", "bank fixture", "one debit", "100,0,0"];
const notes = ["run.sql", "60,40,0", "duplicate request ignored", "none", "container gone", "run.log lines 1-10"];

test("the offline journal accepts the 94 practical objectives and preserves the original prediction", (t) => {
    assert.equal(objectives.size, 94);
    const { run, read, path } = journal(t);
    for (const [id, version, fixture, prediction, evidence] of [
        ["migrate-shop", "17.12 to 18.7", "guided shop", "equal totals", "migration.json integrity"],
        ["backups", "18.7", "larger shop", "one more order", "lab.json checks"],
        ["bank", "17.12", "first round", "one debit", "project-attempts.tsv line 1"],
        ["wal", "18.7", "harbour", "one surviving receipt", "replay.log line 2"],
        ["nodeLimit", "17.12", "LIMIT 3", "no fourth request", "trace.txt frames 2-4"],
    ] as const) {
        const draft = id + ".draft";
        run(["start", id, draft], [version, fixture, "fixture.sql", prediction, "baseline.log"]);
        const original = read(draft);
        run(["finish", draft, id], [...notes.slice(0, 5), evidence]);
        assert.deepEqual(read(draft), original);
        const record = read(id);
        assert.equal(record.attempt, original.attempt);
        assert.equal(record.prediction, prediction);
        assert.equal(record.objective, id);
        assert.equal(record.postgresql, version);
        assert.equal(record.evidence, evidence);
        assert.equal(statSync(path(id)).mode & 0o077, 0);
        assert.match(run(["check", id]), /Unverified/);
    }
});

test("repeats require a new case, keep the prior ID and carry no answers forward", (t) => {
    const { run, read } = journal(t);
    run(["start", "bank", "draft"], setup);
    run(["finish", "draft", "first"], notes);
    assert.match(run(["repeat", "first", "next"], setup, 1), /fixture or seed/);
    const repeat = ["17.12", "two customers", "new input", "two debits", "100,0,0"];
    run(["repeat", "first", "next"], repeat);
    const next = read("next");
    assert.equal(next.repeatOf, read("first").attempt);
    assert.notEqual(next.attempt, next.repeatOf);
    assert.equal(next.prediction, "two debits");
    assert.equal(next.explanation, undefined);
    run(["finish", "next", "first"], notes, 1);
    assert.equal(read("first").repeatOf, null);
});

test("reject unknown IDs, incomplete notes and sensitive fields without echoing values", (t) => {
    const { run, path, read } = journal(t);
    for (const id of ["the-empty-stall", "bogus"]) run(["start", id, "draft"], setup, 1);
    for (const value of ["", "17", "17.12 PGPASSWORD=LEAK"]) {
        assert.match(run(["start", "bank", "draft"], [value, ...setup.slice(1)], 1), /postgresql/);
    }
    run(["start", "bank", "draft"], setup);
    run(["check", "draft"], [], 1);
    assert.match(run(["finish", "draft", "record"], ["postgres://LEAK@host", ...notes.slice(1)], 1), /commands/);
    assert.match(run(["finish", "draft", "record"], [...notes.slice(0, 5), " "], 1), /evidence/);
    assert(!existsSync(path("record")));
    run(["finish", "draft", "record"], notes);
    const record = read("record");
    writeFileSync(
        path("record"),
        JSON.stringify({ ...record, objective: "unknown", assistance: " ", after: "API_KEY=LEAK" }),
    );
    const errors = run(["check", "record"], [], 1);
    for (const key of ["objective", "assistance", "after"]) assert(errors.includes(key));
});
