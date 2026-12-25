import assert from "node:assert/strict";
import { chromium, expect, type APIResponse } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { labResponse, rehearsalEvidence } from "../shared/contracts.ts";
import { rehearsals } from "../shared/rehearsals.ts";

const url = process.argv[2];
assert(url && /^http:\/\/127\.0\.0\.1:\d+$/.test(url));
const browser = await chromium.launch(process.env.CHROMIUM ? { executablePath: process.env.CHROMIUM } : {});
try {
    const page = await browser.newPage();
    page.on("dialog", (dialog) => dialog.accept());
    await page.goto(url + "/#/migrate-shop?lab=backups");
    const endpoint = url + "/api/lab/rehearse";
    for (const fields of [
        { template: "../backups" },
        { command: "id" },
        { image: "postgres" },
        { rows: 100 },
        { retest: "true" },
    ]) {
        const response: APIResponse = await page.request.post(endpoint, {
            headers: { Origin: url },
            data: { id: "migrate-shop", template: "backups", retest: false, ...fields },
        });
        assert.equal(response.status(), 400);
    }
    const picker = page.getByLabel("Browser lab");
    for (const [template, item] of Object.entries(rehearsals)) {
        await picker.selectOption(template);
        await expect(page.locator("#quest-title")).toHaveText(item.title);
        for (const retest of [false, true]) {
            const response = page.waitForResponse(endpoint, { timeout: 120000 });
            await page
                .getByRole("button", { name: retest ? "Repeat on changed data" : "Run guided rehearsal" })
                .click();
            const { error, rehearsal } = labResponse.parse(await (await response).json());
            assert(!error && rehearsal?.verified && rehearsal.cleanedUp, template + " " + error);
            assert.equal(
                rehearsal.cleanup.length,
                template === "backups" ? 5 : ["logical", "physical", "upgrade"].includes(template) ? 4 : 1,
            );
            assert.equal(rehearsal.template, template);
            assert.equal(rehearsal.retest, retest);
            assert.equal(rehearsal.rows === item.rows, !retest);
            assert.match(
                rehearsal.command,
                new RegExp("DRILL_ROWS=" + rehearsal.rows + " ./fieldwork/run.sh " + template + "$"),
            );
            await expect(page.locator(".lab-console [role=status]")).toContainText("Verified · Cleaned up");
            if (retest) await page.reload();
            await expect(page.getByRole("log")).toContainText(rehearsal.command);
            await expect(page.getByText(item.guide, { exact: true })).toHaveCount(retest ? 0 : 1);
            const downloading = page.waitForEvent("download");
            await page.getByRole("button", { name: "Download " + template + " evidence" }).click();
            const json = await readFile(await (await downloading).path(), "utf8");
            assert.deepEqual(rehearsalEvidence.parse(JSON.parse(json)), rehearsal);
            assert.doesNotMatch(json, /PGPASSWORD|local-course-only|[0-9a-f]{48}|docker\.sock|course_admin/);
        }
        console.log(template + " guided and changed-data runs verified.");
    }
} finally {
    await browser.close();
}
