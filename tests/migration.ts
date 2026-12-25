import assert from "node:assert/strict";
import { chromium, expect } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { labEvidence, labResponse } from "../shared/contracts.ts";

const url = process.argv[2];
assert(url && /^http:\/\/127\.0\.0\.1:\d+$/.test(url));
const browser = await chromium.launch(process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {});
try {
    const page = await browser.newPage();
    page.on("dialog", (dialog) => dialog.accept());
    await page.goto(url + "/#/migrate-shop");
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    async function action(name: string, path: string) {
        const response = page.waitForResponse(url + "/api/lab/" + path, { timeout: 90000 });
        await button(name).click();
        const data = labResponse.parse(await (await response).json());
        await expect(button(name === "Stop lab" ? "Start lab" : "Stop lab")).toBeEnabled();
        return data;
    }
    const run = async (cmd: string) => {
        await page.getByLabel("Client command").fill(cmd);
        return action("Run command", "command");
    };
    const verify = () => action("Verify migration", "verify");
    assert((await action("Start lab", "start")).running);
    assert.equal((await verify()).passed, false);
    assert((await run("docker ps")).error);
    assert((await run("psql -h source -c 'SELECT version()'")).output?.includes("PostgreSQL 17"));
    await page.reload();
    await expect(button("Run command")).toBeEnabled();
    await page.getByText("Worked migration", { exact: true }).click();
    const examples = page.locator(".lab-example");
    await expect(examples).toHaveCount(3);
    for (let i = 0; i < 3; i++) {
        await examples.nth(i).click();
        const result = await action("Run command", "command");
        assert.equal(result.error, undefined);
        if (i === 1) assert.match(result.output ?? "", /orders/);
    }
    assert((await run("psql -h destination -c 'SELECT version()'")).output?.includes("PostgreSQL 18"));
    await page.getByLabel("Migration notes").fill("excluded-note");
    const result = await verify();
    assert(result.passed, result.output);
    await expect(page.locator("#quest-state")).toHaveText("Completed");
    assert((await action("Reset lab", "reset")).running);
    assert.equal((await verify()).passed, false);
    assert.equal((await action("Stop lab", "stop")).running, false);
    await page.reload();
    await expect(page.locator("#quest-state")).toHaveText("Completed");
    await expect(button("Start lab")).toBeEnabled();
    const saved = await (await page.request.get(url + "/api/progress")).json();
    assert.equal(saved["migrate-shop"].assistedSolve, true);
    const retest = await action("Start independent retest", "retest");
    assert(retest.retest && retest.evidence);
    assert(retest.evidence.rows > 18);
    assert.notEqual(retest.evidence.attempt, result.evidence?.attempt);
    await page.reload();
    await expect(button("Stop lab")).toBeEnabled();
    await expect(button("Run command")).toBeDisabled();
    await expect(page.getByLabel("Client command")).toHaveValue("");
    await expect(page.getByText("Worked migration", { exact: true })).toHaveCount(0);
    await expect(page.getByLabel("Migration notes")).toHaveCount(0);
    assert.equal((await verify()).passed, false);
    assert((await run("psql -h source --password=excluded-secret")).error);
    assert((await run("pg_restore -l shop.dump")).error);
    const source = await run("psql -h source -At -c 'SELECT count(*) FROM orders'");
    assert(Number(source.output) > 6);
    assert.equal((await run("pg_dump -h source -d shop -Fc -f shop.dump")).error, undefined);
    assert.match((await run("pg_restore -l shop.dump")).output ?? "", /orders/);
    assert.equal((await run("pg_restore -h destination -d shop --exit-on-error shop.dump")).error, undefined);
    assert.equal((await run("psql -h destination -At -c 'SELECT count(*) FROM orders'")).output, source.output);
    const checked = await verify();
    assert(checked.passed && checked.evidence?.verified, checked.output);
    const stopped = await action("Stop lab", "stop");
    assert(stopped.evidence?.cleanedUp);
    await page.reload();
    const downloading = page.waitForEvent("download");
    await button("Download evidence").click();
    const download = await downloading;
    const json = await readFile(await download.path(), "utf8");
    const evidence = labEvidence.parse(JSON.parse(json));
    assert.deepEqual(evidence, stopped.evidence);
    assert.equal(evidence.attempt, retest.evidence.attempt);
    assert.equal(evidence.downtimeMs, checked.evidence.downtimeMs);
    assert(evidence.downtimeMs > 0 && evidence.retest && evidence.verified);
    assert.equal(evidence.sourceVersion, "17.12");
    assert.equal(evidence.destinationVersion, "18.7");
    assert.match(json, /pg_dump/);
    assert.match(json, /pg_restore/);
    assert.match(json, /fail|reject/i);
    assert.doesNotMatch(json, /excluded-secret|password|PGPASSWORD|TABLE DATA|excluded-note/i);
    const progress = await (await page.request.get(url + "/api/progress")).json();
    assert.equal(progress["migrate-shop"].assistedSolve, false);
    assert.equal(progress["migrate-shop"].note, "excluded-note");
    const next = await action("Start independent retest", "retest");
    assert(next.running && next.evidence && !next.evidence.verified);
    assert.notEqual(next.evidence.attempt, evidence.attempt);
    assert.notEqual(next.evidence.rows, evidence.rows);
    // The 15-second status poll must not extend this test's 20-second lease.
    await expect(button("Start lab")).toBeEnabled({ timeout: 45000 });
    console.log("Guided migration, independent retests, evidence, saved progress and idle cleanup passed.");
} finally {
    await browser.close();
}
