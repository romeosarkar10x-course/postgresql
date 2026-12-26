import { projectProbes } from "./project-probes.ts";
import { investigationProbes, probes } from "./investigation-probes.ts";
import { programAnswers, programProbes } from "./program-probes.ts";
import { readProgram, validateProgram } from "../server/programs.ts";
import { changeAnswers, changeProbes } from "./change-probes.ts";
import { reportAnswers, reportProbes } from "./report-probes.ts";
import assert from "node:assert/strict";
import { existsSync, globSync, readFileSync } from "node:fs";
import { test } from "node:test";
import { loadCourse } from "../server/course.ts";
import { rehearsals } from "../shared/rehearsals.ts";
import { inventory, render } from "./course-audit.ts";

test("course evidence is reproducible and each objective has a single mapping", () => {
    assert.equal(
        readFileSync("audit/course.tsv", "utf8"),
        render(),
        "Review changes and regenerate with node tests/course-audit.ts",
    );
    const rows = inventory();
    const ids = new Set(rows.map(([id]) => id));
    assert.equal(ids.size, rows.length);
    const ofKind = (kind: string) =>
        rows
            .filter((row) => row[1] === kind)
            .map((row) => row[0])
            .sort();
    const quests = loadCourse();
    assert.equal(quests.length, 530);
    for (const q of quests)
        assert(
            rows.some(([id, kind]) => q.id === id && q.mode === kind),
            q.id,
        );
    assert.deepEqual(ofKind("lab"), ["migrate-shop"]);
    assert.deepEqual(ofKind("rehearsal"), Object.keys(rehearsals).sort());
    const briefs = readFileSync("fieldwork/projects/README.md", "utf8");
    assert.deepEqual(ofKind("project"), [...briefs.matchAll(/^## .+ · (\w+)$/gm)].map((m) => m[1]).sort());
    const tour = readFileSync("fieldwork/executor.md", "utf8");
    assert.deepEqual(ofKind("source"), [...tour.matchAll(/executor\/(\w+)\.c/g)].map((m) => m[1]).sort());
    for (const row of rows) {
        assert.equal(row.length, 8);
        assert(
            row.every((s) => s.trim()),
            row[0],
        );
        for (const path of row.slice(3, 5)) assert(existsSync(path), path);
        assert(["reference", "scripted", "guided"].includes(row[6]!), row[0]);
    }
});

test("every fieldwork script has a mapping or a documented parent", () => {
    const scripts = new Set(
        inventory()
            .flatMap((row) => row.slice(3, 5))
            .filter((path) => path.endsWith(".sh")),
    );
    for (const helper of [
        "build-ecpg",
        "build-libpq",
        "build-pgxs",
        "libpq/link",
        "build-languages",
        "build-seclabel",
        "offline",
        "single",
        "pair",
        "cluster",
        "replay-incident",
        "oauth", // Separate HTTPS issuer on 18.7 for the authentication objective.
        "gss", // Separate Kerberos fixture for the authentication objective.
        "backup-stage",
        "selective",
        "fallback",
    ])
        scripts.add("fieldwork/" + helper + ".sh");
    assert.deepEqual([...scripts].sort(), globSync("fieldwork/**/*.sh").sort());
});

test("each report has exactly one pair of distinct, applicable SQL substitutions", () => {
    const reports = loadCourse().filter((q) => q.mode === "result");
    assert.equal(reports.length, 264);
    assert.deepEqual(Object.keys(reportProbes).sort(), reports.map((q) => q.id).sort());
    for (const q of reports) {
        const { alternative, mistake } = reportAnswers(q);
        assert.equal(new Set([q.solution, alternative, mistake]).size, 3, q.id);
    }
});

test("each change has exactly one pair of distinct, applicable SQL substitutions", () => {
    const changes = loadCourse().filter((q) => q.mode === "change");
    assert.equal(changes.length, 31);
    assert.deepEqual(Object.keys(changeProbes).sort(), changes.map((q) => q.id).sort());
    for (const q of changes) {
        const { alternative, mistake } = changeAnswers(q);
        assert.equal(new Set([q.solution, alternative, mistake]).size, 3, q.id);
    }
});

test("each program has exactly one pair of distinct submissions that pass syntax and statement checks", () => {
    const programs = loadCourse().filter((q) => q.mode === "program");
    assert.equal(programs.length, 81);
    assert.deepEqual(Object.keys(programProbes).sort(), programs.map((q) => q.id).sort());
    for (const q of programs) {
        const { alternative, mistake, reason } = programAnswers(q);
        assert.equal(new Set([q.solution, alternative, mistake]).size, 3, q.id);
        const { kind, checks } = readProgram("content", q.id);
        validateProgram(alternative, kind);
        validateProgram(mistake, kind);
        assert(
            checks.some(({ label }) => reason.includes(label)),
            q.id,
        );
    }
});

test("each investigation has distinct walkthroughs for accepted and rejected outcomes", () => {
    const investigations = loadCourse().filter((q) => q.mode === "investigation");
    assert.equal(investigations.length, 17);
    assert.deepEqual(Object.keys(probes).sort(), investigations.map((q) => q.id).sort());
    for (const q of investigations) {
        const { alternative, mistake } = investigationProbes(q);
        assert.notDeepEqual(alternative, mistake, q.id);
        assert.notDeepEqual(alternative, q.walkthrough, q.id);
        assert.notDeepEqual(mistake, q.walkthrough, q.id);
    }
});

test("each commission has distinct scripted submissions and an expected rejection", () => {
    const projects = inventory().filter((row) => row[1] === "project");
    assert.equal(projects.length, 6);
    assert.deepEqual(Object.keys(projectProbes).sort(), projects.map(([id]) => id).sort());
    for (const [id, p] of Object.entries(projectProbes)) {
        const answers = [p.reference, p.alternative, p.mistake];
        assert(p.failure.trim(), id);
        if (p.retest) {
            answers.push(p.retest.mistake);
            assert(p.retest.failure.trim(), id);
        }
        assert.equal(new Set(answers.map((answer) => answer.trim())).size, answers.length, id);
        assert(
            answers.every((answer) => answer.trim()),
            id,
        );
        assert(
            projects.some(
                (row) => row[0] === id && row[6] === "scripted" && row[5]?.includes("tests/project-probes.ts"),
            ),
            id,
        );
    }
});
