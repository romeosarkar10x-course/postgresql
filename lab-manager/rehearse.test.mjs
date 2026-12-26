import assert from "node:assert/strict";
import test from "node:test";
import { InputError } from "./commands.mjs";
import { verified } from "./checkpoints.ts";
import { newAttempt, validateRun } from "./rehearse.mjs";
import { rehearsals } from "../shared/rehearsals.ts";

test("only a fixed template and a boolean mode reach the manager", () => {
    const valid = { template: "physical", retest: false };
    for (const body of [
        null,
        [],
        {},
        { template: "physical" },
        ...["move", "../physical", "constructor", "__proto__", ["physical"], "physical; id"].map((template) => ({
            ...valid,
            template,
        })),
        ...["command", "image", "mounts", "script", "network", "rows", "password", "env", "retest"].map((key) => ({
            ...valid,
            [key]: "x",
        })),
    ])
        assert.throws(() => validateRun(body), InputError);
});
test("changed-data fixtures always differ and each drill requires more than a successful process", () => {
    for (const template of Object.keys(rehearsals)) {
        const request = { template, retest: false };
        validateRun(request);
        const guided = newAttempt(request);
        const repeat = newAttempt({ ...request, retest: true });
        assert.notEqual(repeat.rows, guided.rows);
        assert.notEqual(repeat.rows, newAttempt({ ...request, retest: true }).rows);
        assert.equal(verified({ ...guided, output: "Success" }), false);
    }
});
test("evidence cannot be reused for a different template, phase or row count", () => {
    const report = newAttempt({ template: "physical", retest: false });
    report.output = [
        "Replay reached 0/A. Zero bytes outstanding through 0/A.",
        "Source stopped and checkout disconnected.",
        `Reconnected to destination. Request ${report.rows + 1} present before retry. Retry inserted zero rows.`,
        `Verified ${report.rows + 2} unique payments with no missing, extra or incorrect effects.`,
    ].join("\n");
    assert(verified(report));
    assert(!verified({ ...report, template: "logical" }));
    assert(!verified({ ...report, rows: report.rows + 1 }));
    assert(!verified({ ...report, output: report.output.split("\n").slice(1).join("\n") }));
});
