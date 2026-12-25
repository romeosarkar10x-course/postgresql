import assert from "node:assert/strict";
import { test } from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { Report } from "./evidence.mjs";
import { parseCommand } from "./commands.mjs";

test("each attempt has independent timing and a fresh identity", async () => {
    const practice = new Report(false, "17.12", "18.7", 18);
    const retest = new Report(true, "17.12", "18.7", 30);
    assert.notEqual(practice.snapshot().attempt, retest.snapshot().attempt);
    assert.equal(retest.snapshot().retest, true);
    assert.equal(retest.snapshot().rows, 30);
    retest.verify(false, "Missing tables");
    await delay(10);
    retest.verify(true, "Matched");
    const first = retest.snapshot();
    assert(first.downtimeMs > 0);
    assert(first.verified);
    await delay(10);
    retest.command(parseCommand("pg_restore -l shop.dump"), true);
    assert(retest.snapshot().verified);
    retest.command(parseCommand("pg_restore -h destination --clean --if-exists shop.dump"), false);
    assert(!retest.snapshot().verified);
    retest.verify(true, "Matched");
    assert.equal(retest.snapshot().downtimeMs, first.downtimeMs);
    retest.close("Removed");
    retest.close("Repeated stop");
    const stopped = retest.snapshot();
    assert(stopped.verified && stopped.cleanedUp);
    assert.equal(stopped.events.at(-1).outcome, "Removed");
    assert.equal(stopped.downtimeMs, first.downtimeMs);
    assert(!practice.snapshot().verified);
});

test("reports describe intent without recording command text or raw output", () => {
    const report = new Report(false, "17.12", "18.7", 18);
    report.command(parseCommand("psql -h source -U postgres -c 'SELECT * FROM customers ORDER BY id LIMIT 123'"), true);
    report.command(parseCommand("pg_dump --host=source -U postgres -Fc -f shop.dump"), true);
    report.command(parseCommand("pg_restore -h destination -e -O shop.dump"), true);
    const json = JSON.stringify(report.snapshot());
    assert.doesNotMatch(json, /SELECT|customers|123'|postgres/);
    assert.match(json, /psql -h source/);
    assert.match(json, /pg_dump -h source/);
    assert.match(json, /pg_restore -h destination -d shop --no-owner --exit-on-error/);
});

test("activity is bounded and ending an unfinished run stops its clock", async () => {
    const report = new Report(true, "17.12", "18.7", 27);
    for (let i = 0; i < 150; i++) report.record("Invalid command", "Rejected by command policy");
    report.close("Idle timeout");
    const stopped = report.snapshot();
    assert.equal(stopped.events.length, 100);
    assert.equal(stopped.events[0].action, "Independent retest");
    assert.equal(stopped.events.at(-1).action, "Cleanup");
    assert.equal(stopped.verified, false);
    await delay(10);
    assert.equal(report.snapshot().downtimeMs, stopped.downtimeMs);
});
