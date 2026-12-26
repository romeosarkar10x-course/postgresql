import { loadCourse } from "../server/course.ts";
import { test, expect, type Page } from "@playwright/test";
import { readFileSync } from "node:fs";
const quests = loadCourse();
const opening = quests.find((q) => q.id === "the-extra-receipts")!;
const editor = (p: Page) => p.locator(".cm-content:visible");
const button = (p: Page, name: string) => p.getByRole("button", { name, exact: true });
const results = (p: Page) => p.locator('[data-component="Results"]:visible');
async function sql(page: Page, text: string) {
    const input = editor(page);
    await input.click();
    await input.press("Control+a");
    await page.keyboard.insertText(text);
}
async function reset(page: Page, scale = "small") {
    await button(page, "Lab settings").click();
    await page.locator("#scale").selectOption(scale);
    await button(page, "Rebuild lab").click();
    await expect(page.getByText("Lab rebuilt", { exact: false })).toBeVisible({
        timeout: 30000,
    });
    await expect(button(page, "Run all")).toBeEnabled();
}
test("workbench, scripts, pagination, plans and casebook", async ({ page }) => {
    await page.goto("/#/" + opening.id);
    await expect(editor(page)).toContainText("payment_id");
    await expect(button(page, "Run statement")).toBeEnabled();
    await editor(page).press("Control+Enter");
    await expect(results(page)).toContainText("payment_id");
    await sql(page, "SELECT 123 AS first_value; SELECT 456 AS second_value;");
    await button(page, "Run all").click();
    await expect(results(page)).toContainText("123");
    await sql(page, "SELECT 11; SELECT 1/0;");
    await button(page, "Run all").click();
    await expect(results(page)).toContainText("Statement 2");
    await sql(page, "SELECT 987 AS chosen; SELECT 1/0");
    await editor(page).press("Home");
    await editor(page).press("Control+Shift+ArrowRight");
    await editor(page).press("Control+Shift+ArrowRight");
    await button(page, "Run selection").click();
    await expect(results(page)).toContainText("987");
    await sql(page, "SELECT pg_sleep(7)");
    await editor(page).press("Control+Enter");
    await expect(button(page, "Stop")).toBeVisible();
    await page.getByLabel("Database session").selectOption("B");
    await expect(button(page, "Run statement")).toBeEnabled();
    await page.getByLabel("Database session").selectOption("A");
    await button(page, "Stop").click();
    await expect(results(page)).toContainText("Stopped");
    await sql(page, "UPDATE orders SET total=total RETURNING id");
    await editor(page).press("Control+Enter");
    await button(page, "Next page").click();
    await expect(button(page, "Previous page")).toBeEnabled();
    await sql(page, opening.solution);
    await button(page, "Explain").click();
    await expect(page.getByText("Latest plan")).toBeVisible();
    await button(page, "Submit").click();
    await expect(page.getByText(/Signed off/)).toBeVisible();
    await button(page, "Runs").click();
    await expect(page.locator("#pane-runs details").first()).toBeVisible();
    await page.reload();
    await expect(editor(page)).toContainText(opening.solution.slice(0, 12));
    await button(page, "Casebook").click();
    const file = page.waitForEvent("download");
    await button(page, "Export casebook").click();
    const exported = readFileSync(await (await file).path(), "utf8");
    expect(exported.match(/UPDATE orders SET total=total RETURNING id/g)).toHaveLength(1);
    await page.getByRole("dialog").getByText("Close").click();
    for (const scale of ["large", "small"]) {
        await reset(page, scale);
        await sql(page, "SELECT count(*)::int FROM orders");
        await editor(page).press("Control+Enter");
        await expect(results(page)).toContainText(scale === "large" ? "60101" : "101");
    }
    await page.setViewportSize({ width: 390, height: 800 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(390);
});

for (const id of ["two-counts", "blocked-clerk", "night-watch", "recovery-watch"]) {
    test(id + " retains both sessions throughout the walkthrough", async ({ page }) => {
        const q = quests.find((q) => q.id === id)!;
        await page.goto("/#/" + id);
        await expect(button(page, "Run all")).toBeEnabled();
        await reset(page);
        await page.getByText("Guided lab steps").click();
        for (const [i, step] of q.walkthrough.entries()) {
            await button(page, "Load step in editor").nth(i).click();
            await expect(page.getByLabel("Database session")).toHaveValue(step.session);
            await expect(editor(page)).toContainText(step.sql.slice(0, 20));
            await button(page, "Run statement").click();
            await expect(button(page, "Run statement")).toBeEnabled();
            if (step.expectedError)
                await expect(page.getByText("SQLSTATE " + step.expectedError, { exact: true })).toBeVisible();
            else await expect(results(page)).toBeVisible();
        }
        await button(page, "Notes").click();
        if (q.conclusion) {
            const answer = q.conclusion.choices[q.conclusion.answer]!;
            await page.getByRole("radio", { name: answer }).check();
            await button(page, "SQL").click();
            await button(page, "Notes").click();
            await expect(page.getByRole("radio", { name: answer })).toBeChecked();
        }
        await page
            .locator("#note")
            .fill(
                (id === "two-counts" ? "RR 101 101 102 RC 102 103 103 " : "") +
                    "Recorded both sessions and compared visibility after commit.",
            );
        await sql(page, q.solution);
        await button(page, "Submit").click();
        await expect(page.getByText(/Recorded the experiment steps/)).toBeVisible();
    });
}

test("explorer settings stay scoped and Data tabs cannot be submitted", async ({ page }) => {
    await page.goto("/#/the-extra-receipts");
    const shell = page.locator(".brief");
    const color = await shell.evaluate((el) => getComputedStyle(el).color);
    await button(page, "Editor settings").click();
    await page.getByRole("combobox", { name: "Theme" }).click();
    await page.getByRole("option", { name: "Dark" }).click();
    await page.getByRole("dialog").getByText("Close").click();
    await expect(page.locator('[data-component="Root"]:visible')).toHaveAttribute("data-uidex-theme", "dark");
    expect(await shell.evaluate((el) => getComputedStyle(el).color)).toBe(color);
    await button(page, "Show tables").click();
    await button(page, "orders").click();
    await expect(button(page, "Submit")).toBeDisabled();
    await expect(results(page)).toContainText("merchant_id");
});

test("Practice navigation, hints and saved work", async ({ page }) => {
    await page.goto("/#/" + opening.id);
    await page.locator("summary").filter({ hasText: "Practice" }).click();
    const q = quests.find((q) => q.id === "anonymous-orders")!;
    await page.getByRole("link", { name: q.title }).click();
    await page.getByText("Hints", { exact: true }).click();
    await button(page, "Reveal a hint").click();
    await expect(page.getByText(q.hints[0]!, { exact: true })).toBeVisible();
    await sql(page, "SELECT 44 AS wrong");
    await button(page, "Submit").click();
    await expect(page.getByText(/Expected columns/)).toBeVisible();
    await sql(page, q.solution);
    await button(page, "Submit").click();
    await expect(page.getByText(/Signed off/)).toBeVisible();
    await page.reload();
    await expect(editor(page)).toContainText("identified");
    await expect(page.locator("#quest-state")).toHaveText("Completed");
    await button(page, "Notes").click();
    await page.locator("#note").fill("Keep this observation");
    await page.getByText(/Filter quests/).click();
    await page.getByRole("combobox", { name: "Progress", exact: true }).selectOption("Assisted solves");
    await expect(page.locator("#quest-list")).toContainText("Names on receipts");
    await button(page, "Retry from blank").click();
    await expect(editor(page).locator(".cm-placeholder")).toBeVisible();
    await expect(button(page, "Submit")).toBeDisabled();
    await button(page, "Notes").click();
    await expect(page.locator("#note")).toHaveValue("Keep this observation");
});
test("isolated migration submits the entire tab", async ({ page }) => {
    await page.goto("/#/stock-floor");
    await expect(button(page, "Run statement")).toBeEnabled();
    await sql(page, "UPDATE stock SET units=0 WHERE units<0");
    await button(page, "Submit").click();
    await expect(page.getByText(/Add and validate/)).toBeVisible();
    await sql(page, quests.find((q) => q.id === "stock-floor")!.solution);
    await button(page, "Submit").click();
    await expect(page.getByText(/Signed off/)).toBeVisible();
});
test("production skills connect terminal drills to quests", async ({ page }) => {
    await page.goto("/#/the-extra-receipts");
    await page.getByText("Production skills", { exact: true }).click();
    await expect(page.locator(".production")).toContainText("./fieldwork/run.sh rescue");
    await page.getByRole("link", { name: "Migrations under load" }).click();
    await expect(page.locator("#quest-title")).toHaveText("Below zero");
});
test("find a schema decision, review a mistake and retain notes on retry", async ({ page }) => {
    const q = quests.find((q) => q.id === "optional-code")!;
    await page.goto("/#/" + opening.id);
    await page.getByText(/Filter quests/).click();
    await page.getByLabel("Search quests").fill("optional-code");
    await page.getByRole("link", { name: q.title }).click();
    const wrong = Object.keys(q.corrections!)[0]!;
    await page.getByRole("radio", { name: wrong, exact: true }).check();
    await button(page, "Check response").click();
    await expect(page.locator(".decision").getByRole("status")).toContainText(q.corrections![wrong]!);
    await page.getByLabel("Case notes (self-review)").fill("Check two nulls for the same stall.");
    await page.getByRole("radio", { name: q.solution, exact: true }).check();
    await button(page, "Check response").click();
    await expect(page.locator("#quest-state")).toHaveText("Completed");
    await page.reload();
    await expect(page.getByRole("radio", { name: q.solution, exact: true })).toBeChecked();
    await button(page, "Retry from blank").click();
    await expect(page.locator("input:checked")).toHaveCount(0);
    await expect(page.getByLabel("Case notes (self-review)")).toHaveValue("Check two nulls for the same stall.");
});

test("matching saves partial pairs, explains mistakes and supports a blank retry", async ({ page }) => {
    const q = quests.find((q) => q.id === "match-contracts")!;
    await page.goto("/#/" + q.id);
    const choices = page.locator(".pair select");
    const answers: string[] = JSON.parse(q.solution);
    await choices.first().selectOption(answers[1]!);
    await expect(button(page, "Check matches")).toBeDisabled();
    await page.reload();
    await expect(choices.first()).toHaveValue(answers[1]!);
    for (let i = 1; i < answers.length; i++) await choices.nth(i).selectOption(answers[(i + 1) % answers.length]!);
    await button(page, "Check matches").click();
    await expect(page.locator(".decision [role=status]")).toContainText("Revisit");
    for (const [i, answer] of answers.entries()) await choices.nth(i).selectOption(answer);
    await button(page, "Check matches").click();
    await expect(page.locator("#quest-state")).toHaveText("Completed");
    await button(page, "Retry from blank").click();
    await expect(choices.first()).toHaveValue("");
});

test("program submission grades a fresh database and preserves notes", async ({ page }) => {
    const q = quests.find((q) => q.id === "freight-brackets")!;
    await page.goto("/#/" + q.id);
    await startAttempt(page);
    const input = page.getByLabel("SQL definitions");
    await input.fill(q.solution.replace("ceil", "floor"));
    await button(page, "Submit program").click();
    await expect(page.locator(".decision [role=status]")).toContainText("Check failed");
    await page.getByLabel("Case notes").fill("Try both sides of the 48 kg boundary.");
    await input.fill(q.solution);
    await button(page, "Submit program").click();
    await expect(page.locator("#quest-state")).toHaveText("Completed");
    const evidence = await exportAttempt(page);
    expect(evidence).not.toContain("48 kg boundary");
    expect(JSON.parse(evidence)).toMatchObject({
        seed: "content/programs/freight-brackets.json5",
        postgresql: expect.stringMatching(/^\d+\.\d+/),
        submissions: [{ outcome: "failed" }, { sql: q.solution.trim(), outcome: "passed" }],
        graderCleanup: "Temporary database and role dropped",
    });
    await page.reload();
    await expect(input).toHaveValue(q.solution);
    await button(page, "Retry from blank").click();
    await expect(input).toHaveValue("");
    await expect(page.getByLabel("Case notes")).toHaveValue("Try both sides of the 48 kg boundary.");
});

test("a competing transaction changes the correct claim on replay", async ({ page }) => {
    const q = quests.find((q) => q.id === "busy-dispatch")!;
    await page.goto("/#/" + q.id);
    const input = page.getByLabel("SQL script");
    await input.fill("UPDATE job SET taken=true WHERE id=2");
    await button(page, "Submit script").click();
    await expect(page.locator(".decision [role=status]")).toContainText("lock changes");
    await input.fill(q.solution);
    await button(page, "Submit script").click();
    await expect(page.locator("#quest-state")).toHaveText("Completed");
});

test("follow a modeling path, repair its starter and open an independent retest", async ({ page }) => {
    const q = quests.find((q) => q.id === "paired-address")!;
    await page.goto("/#/paired-reference");
    const path = page.getByRole("navigation", { name: "Practice path" });
    await path.getByText(/Next · Debug/).click();
    const input = page.getByLabel("SQL script");
    await expect(input).toHaveValue(q.starter);
    await button(page, "Submit script").click();
    await expect(page.locator(".decision [role=status]")).not.toBeEmpty();
    await input.fill(q.solution);
    await button(page, "Submit script").click();
    await expect(page.locator("#quest-state")).toHaveText("Completed");
    await path.getByText(/Next · Independent/).click();
    await expect(input).toHaveValue("");
    await path.getByText(/Next · Transfer/).click();
    await expect(page).toHaveURL(/research-observations$/);
    await expect(input).toHaveValue("");
});

test("find a MariaDB migration pair and repair the PostgreSQL translation", async ({ page }) => {
    const q = quests.find((q) => q.id === "port-routing-label")!;
    await page.goto("/#/" + opening.id);
    await page.getByText(/Filter quests/).click();
    await page.getByLabel("Search quests").fill("MariaDB migration");
    await expect(page.locator("#quest-list .quest-link")).toHaveCount(10);
    await page.getByRole("link", { name: q.title }).click();
    await expect(editor(page)).toContainText("concat(");
    await button(page, "Submit").click();
    await expect(page.getByText(/Visible fixture expected/).first()).toBeVisible();
    await sql(page, q.solution);
    await button(page, "Submit").click();
    await expect(page.locator("#quest-state")).toHaveText("Completed");
    await page.getByRole("link", { name: quests.find((item) => item.id === "port-plan-order")!.title }).click();
    await expect(editor(page).locator(".cm-placeholder")).toBeVisible();
});

test("the migration quest explains the opt-in when the manager is disabled", async ({ page }) => {
    await page.goto("/#/migrate-shop");
    await expect(page.getByRole("alert")).toContainText("Labs are disabled");
    await expect(page.getByLabel("Client command")).toHaveValue("psql -h source -d shop -c '\\dt'");
    await expect(button(page, "Verify migration")).toBeDisabled();
    await expect(page.locator(".lab-console")).toContainText("docker compose -f compose.yaml -f compose.labs.yaml");
});

async function startAttempt(page: Page) {
    await page.getByText("Attempt record", { exact: true }).click();
    await expect(button(page, "Start attempt")).toBeDisabled();
    await page.getByRole("textbox", { name: "Prediction", exact: true }).fill("I expect one receipt.");
    await page.getByLabel("Before · starting state").fill("Two matching payments.");
    await button(page, "Start attempt").click();
    await expect(button(page, "Preview attempt")).toBeVisible();
    await expect(page.getByRole("textbox", { name: "Prediction", exact: true })).toBeDisabled();
}
async function exportAttempt(page: Page) {
    await button(page, "Preview attempt").click();
    const file = page.waitForEvent("download");
    await button(page, "Export attempt").click();
    return readFileSync(await (await file).path(), "utf8");
}
test("attempt export excludes previous runs and reports the current result", async ({ page }) => {
    await page.goto("/#/" + opening.id);
    await expect(button(page, "Run all")).toBeEnabled();
    await reset(page);
    await sql(page, "SELECT 1876 AS prior_attempt");
    await button(page, "Run all").click();
    await expect(results(page)).toContainText("1876");
    await startAttempt(page);
    await page.getByText("Hints", { exact: true }).click();
    await button(page, "Reveal a hint").click();
    await sql(page, opening.solution);
    await button(page, "Submit").click();
    await expect(page.getByText(/Signed off/)).toBeVisible();
    await page.getByLabel("After · measured result").fill("One receipt.");
    await page.getByLabel("Explain the difference").fill("password=withhold-me");
    const text = await exportAttempt(page);
    expect(text).not.toContain("prior_attempt");
    expect(text).not.toContain("withhold-me");
    expect(JSON.parse(text)).toMatchObject({
        exercise: opening.id,
        postgresql: expect.stringMatching(/^\d+\.\d+/),
        startingScale: "small",
        prediction: "I expect one receipt.",
        after: "One receipt.",
        outcome: "passed",
        hintOrSolutionFlagSeen: true,
        runs: [{ action: "submit" }],
        missing: ["explanation", "assistance", "cleanup"],
    });
});

for (const id of ["optional-code", "match-contracts"]) {
    test("record recognition and changed-case reasoning for " + id, async ({ page }) => {
        const q = quests.find((q) => q.id === id)!;
        const matching = q.mode === "matching";
        const correct: string[] = matching ? JSON.parse(q.solution) : [q.solution];
        const wrong = matching ? [correct[1]!, correct[0]!, ...correct.slice(2)] : ["UNIQUE (stall_id, code)"];
        const changed = matching ? "Read a different rate tomorrow." : "Allow many missing codes per stall.";
        const alternative = matching
            ? "A lookup can change between statements. STABLE allows that. STRICT skips calls on nulls."
            : "Two missing codes collide only with NULLS NOT DISTINCT. Ordinary uniqueness suits the relaxed rule.";
        const mistake = matching ? "IMMUTABLE skips calls on nulls." : "Ordinary uniqueness rejects a second NULL.";
        await page.goto("/#/" + id);
        await page.getByText("Attempt record", { exact: true }).click();
        await page.getByLabel("Prediction", { exact: true }).fill(mistake);
        await expect(button(page, "Start attempt")).toBeDisabled();
        await page.getByLabel("Changed case · new assumption").fill(changed);
        await button(page, "Start attempt").click();
        await expect(page.getByLabel("Changed case · new assumption")).toBeDisabled();
        const notes = page.getByLabel("Case notes (self-review)");
        async function check(answers: string[], reasoning: string) {
            if (matching) {
                for (const [i, answer] of answers.entries())
                    await page.locator(".pair select").nth(i).selectOption(answer);
            } else await page.getByRole("radio", { name: answers[0]!, exact: true }).check();
            await notes.fill(reasoning);
            await button(page, matching ? "Check matches" : "Check response").click();
        }
        await check(wrong, mistake);
        await expect(page.locator(".decision [role=status]")).toHaveAttribute("data-kind", "error");
        await page.getByText("Field guide", { exact: true }).click();
        await check(correct, alternative);
        await expect(page.locator(".decision [role=status]")).toHaveAttribute("data-kind", "success");
        await button(page, "Retry from blank").click();
        await expect(notes).toHaveValue(alternative);
        await expect(page.locator(".decision [role=status]")).toBeEmpty();
        await page.getByText(/Attempt record · recording/).click();
        await page.getByLabel("Explain both cases and cite the source").fill(alternative);
        await page.getByLabel("Help used, including examples").fill("Field guide and feedback");
        await page.getByLabel("Reset or remaining draft").fill("Cleared selections");
        const record = JSON.parse(await exportAttempt(page));
        expect(record).toMatchObject({
            exercise: id,
            postgresql: expect.stringMatching(/^\d+\.\d+/),
            changedCase: changed,
            prediction: mistake,
            explanation: alternative,
            fieldGuideSeen: true,
            recognition: "passed",
            retries: [expect.any(String)],
            missing: ["after"],
            submissions: [
                { answers: wrong, reasoning: mistake, recognition: "failed" },
                { answers: correct, reasoning: alternative, recognition: "passed" },
            ],
        });
        await button(page, "Close").click();
        await button(page, "Discard attempt").click();
        await expect(page.getByLabel("Prediction", { exact: true })).toHaveValue("");
        await expect(page.getByLabel("Changed case · new assumption")).toHaveValue("");
    });
}
