import assert from "node:assert/strict";
import { chromium, expect } from "@playwright/test";
import { labResponse } from "../shared/contracts.ts";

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
    assert((await action("Start lab", "start")).running);
    // The 15-second status poll must not extend this test's 20-second lease.
    await expect(button("Start lab")).toBeEnabled({ timeout: 45000 });
    console.log("Browser migration, verification, reset, stop, saved progress and idle cleanup passed.");
} finally {
    await browser.close();
}
