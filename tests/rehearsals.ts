import assert from "node:assert/strict";
import { chromium, expect, type APIResponse } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { labResponse, rehearsalEvidence } from "../shared/contracts.ts";
import { verified } from "../lab-manager/checkpoints.ts";
import { rehearsals, type Rehearsal } from "../shared/rehearsals.ts";

// Reviewers may cite a compact set of relevant lines from the original report.
// Select these independently of the manager and check that they still suffice.
const excerpts: Record<Rehearsal, RegExp> = {
    backups: /clerk_rows=/,
    corruption: /Permission denied|recovery ended|stopping before commit|\|.*123|Verified all/,
    rollout: /Interrupted batch|Invalid unique|after commit|parcel weights|parcels on both/,
    connections: /administrator canceled|Attempt 3|Retry limit|recovered[.]/,
    monitoring: /Incident report|^\w+ \d+ \d+ \d+ \d+ /,
    availability: /authentication failed|certificate verify|endpoint down|survived promotion|retried|charges, zero/,
    upgrade: /highest five|reserved one|Promotion blocked|Fallback verified/,
    physical: /Zero bytes|Source stopped|Retry inserted|unique payments/,
    logical: /replica identity|writer disconnected|rows match|Source remains fenced/,
    compare: /rows, hstore|Rollback verified/,
};

// Keep the success summaries but corrupt one independent observation.
const mistakes: Record<Rehearsal, [RegExp, string]> = {
    backups: [/lost_orders=2/, "lost_orders=1"],
    corruption: [/20\s*\|\s*123/, "20 | 20"],
    rollout: [/444 g after commit/, "444000 g after commit"],
    connections: [/Attempt 3 SQLSTATE 55P03/, "Attempt 3 SQLSTATE 57014"],
    monitoring: [/verified restored receipts/, "skipped restore"],
    availability: [/survived promotion before retry/, "missing before retry"],
    upgrade: [/fresh connection saw 9 units/, "fresh connection saw 10 units"],
    physical: [/Retry inserted zero rows/, "Retry inserted one row"],
    logical: [/Sequence advanced from unused to \d+/, "Sequence advanced from unused to 1"],
    compare: [/fresh session sees 9 units/, "fresh session sees 7 units"],
};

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
        await expect(page.locator("#task")).toHaveText(item.prediction);
        await expect(page.getByText(item.invariant, { exact: true })).toHaveCount(0);
        let guidedAttempt;
        for (const retest of [false, true]) {
            const response = page.waitForResponse(endpoint, { timeout: 120000 });
            await page
                .getByRole("button", { name: retest ? "Repeat on changed data" : "Run guided rehearsal" })
                .click();
            const { error, rehearsal } = labResponse.parse(await (await response).json());
            assert(!error && rehearsal?.verified && rehearsal.cleanedUp, template + " " + error);
            assert.equal(
                rehearsal.cleanup.length,
                template === "backups" ? 7 : ["logical", "physical", "upgrade"].includes(template) ? 4 : 1,
            );
            assert.equal(rehearsal.template, template);
            assert.equal(rehearsal.retest, retest);
            assert.deepEqual(
                rehearsal.pinnedReleases,
                ["upgrade", "logical", "compare"].includes(template) ? ["17.12", "18.7"] : ["17.12"],
            );
            if (retest) assert.notEqual(rehearsal.attempt, guidedAttempt);
            else guidedAttempt = rehearsal.attempt;
            assert(verified(rehearsal));
            const lines = rehearsal.output.trim().split("\n");
            const excerpt = lines.filter((line) => excerpts[rehearsal.template].test(line));
            assert(excerpt.length < lines.length, template);
            assert(verified({ ...rehearsal, output: excerpt.join("\n") }), template);
            assert(!verified({ ...rehearsal, rows: rehearsal.rows + 1 }), template);
            const [pattern, wrong] = mistakes[rehearsal.template];
            const output = rehearsal.output.replace(pattern, wrong);
            assert.notEqual(output, rehearsal.output, template);
            assert(!verified({ ...rehearsal, output }), template);
            assert.equal(rehearsal.rows === item.rows, !retest);
            assert.match(
                rehearsal.command,
                new RegExp("DRILL_ROWS=" + rehearsal.rows + " ./fieldwork/run.sh " + template + "$"),
            );
            await expect(page.locator(".lab-console [role=status]")).toContainText("Verified · Cleaned up");
            if (retest) await page.reload();
            await expect(page.getByRole("log")).toContainText(rehearsal.command);
            await expect(page.getByText(item.invariant, { exact: true })).toHaveCount(retest ? 0 : 1);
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
