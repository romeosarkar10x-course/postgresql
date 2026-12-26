import { readFileSync } from "node:fs";
import { randomBytes, randomInt, randomUUID } from "node:crypto";
import { rehearsals, isRehearsal } from "../shared/rehearsals.ts";
import { InputError } from "./commands.mjs";

export const comparisonImage = "ledger-compare:17-18";
const previous = new Map();
export function validateRun(body) {
    if (!body || !isRehearsal(body.template) || typeof body.retest !== "boolean" || Object.keys(body).length !== 2)
        throw new InputError("Choose a rehearsal and run mode.");
}
export function newAttempt({ template, retest }) {
    const { scenario, invariant, rows: base } = rehearsals[template];
    let rows = base;
    if (retest) {
        do rows = base + randomInt(1, 21);
        while (rows === previous.get(template));
        previous.set(template, rows);
    }
    return {
        template,
        retest,
        rows,
        scenario,
        invariant,
        attempt: randomUUID(),
        startedAt: new Date().toISOString(),
        command: `DRILL_ROWS=${rows} ./fieldwork/run.sh ${template}`,
        output: "",
        verified: false,
        cleanup: [],
        cleanedUp: false,
    };
}

// A zero exit means the script's SQL and shell assertions passed. Also require
// evidence for the requested topology and fixture, never a generic success line.
const checkpoints = {
    backups: (n) => [`logical clerk_rows=${n} `, `physical clerk_rows=${n + 1} `, "lost_orders=2", "lost_orders=1"],
    corruption: (n) => [
        "recovery ended before configured recovery target",
        "recovery stopping before commit",
        `Verified all ${n + 1} receipts`,
    ],
    rollout: (n) => [
        "Interrupted batch rolled back",
        "Invalid unique index detected",
        `Verified ${n + 3} parcels on both servers.`,
    ],
    connections: (n) => [
        "Fresh administrator canceled",
        "Retry limit reached",
        `Orders 1 and ${n} charged exactly once each.`,
    ],
    monitoring: (n) => [
        `Incident report for ${n} receipts`,
        ...[
            "lookup_ms",
            "blocked_clerks",
            "scratch_bytes",
            "wal_bytes_per_batch",
            "heap_pages_without_visibility_bit",
            "replay_gap_bytes",
            "backup_age_ms",
        ].map((key) => "\n" + key + " "),
    ],
    availability: (n) => [
        "certificate verify failed",
        "endpoint down",
        ...[5433, 5432].map((p) => `Port ${p} verified ${n + 2} charges`),
    ],
    upgrade: (n) => [`PostgreSQL 17, ${n} items`, `PostgreSQL 18, ${n} items`, "SQLSTATE 42501", "Fallback verified."],
    physical: (n) => [
        "Zero bytes outstanding",
        "Source stopped and checkout disconnected",
        `Verified ${n + 2} unique payments`,
    ],
    logical: (n) => [
        "Primary key installed",
        `all ${n + 1} rows match`,
        `PostgreSQL 18 accepted payment ${n + 4}. Source remains fenced.`,
    ],
    compare: (n) => [
        `logical on PostgreSQL 18, ${n} rows`,
        `upgraded on PostgreSQL 18, ${n} rows`,
        "Rollback verified on 17.",
    ],
};
export function verified({ template, rows, output }) {
    return checkpoints[template](rows).every((check) => output.includes(check));
}

function script(name) {
    return readFileSync(new URL("../fieldwork/" + name + ".sh", import.meta.url), "utf8");
}
const cluster = script("cluster");
export async function runAttempt(
    report,
    { create, execute, docker, remove, waitReady, network, volume, sourceImage, targetImage, comparisonId },
) {
    const { template, rows } = report;
    const password = randomBytes(24).toString("hex");
    const env = ["DRILL_ROWS=" + rows, "HOME=/tmp"];
    async function run(id, name, ...args) {
        // Only packaged source and manager-generated arguments. Do not pass stderr
        // (which can contain connection details) or failed commands to the browser.
        const body = script(name).replace(". /fieldwork/cluster.sh", () => cluster);
        const shell = body.startsWith("#!/bin/bash") ? "bash" : "sh";
        const result = await execute(id, [shell, "-c", body, name, ...args], 60, true);
        if (!result.ok) throw Error("Failed fieldwork stage: " + name);
        const output = result.output.replaceAll(password, "[redacted]");
        if (name === "backup-stage" && args[0] === "source") {
            if (!/^\d{13}$/.test(output)) throw Error("Missing failure timestamp.");
            return output;
        }
        report.output += output + "\n";
    }

    if (template === "backups") {
        const store = await volume("offsite");
        const escrow = await volume("escrow");
        const storage = (role) =>
            (role === "source" ? [store] : [store, escrow]).map((Source, i) => ({
                Type: "volume",
                Source,
                Target: i ? "/var/run/postgresql" : "/var/lib/postgresql/data",
                ReadOnly: role !== "source" && role !== "custodian",
                VolumeOptions: { NoCopy: true },
            }));
        // Keep tmpfs mounted read-only until cleanup, including the gap after source removal.
        await create("keeper", "none", password, { env, mounts: storage("keeper") });
        async function stage(role, timestamp) {
            const id = await create(role, "none", password, { env, mounts: storage(role) });
            const result = await run(id, "backup-stage", role, timestamp ?? "");
            await remove("/containers/" + id + "?force=true&v=true");
            report.cleanup.push("Removed " + role + " container and temporary files");
            return result;
        }
        report.output = "RPO=5000ms RTO=30000ms\n";
        await stage("custodian");
        const failure = await stage("source");
        report.output += "Source removed. Encrypted backups and separate escrow remain.\n";
        // Always settle both restores before cleanup can remove storage.
        const restores = await Promise.allSettled([stage("logical", failure), stage("physical", failure)]);
        for (const result of restores) if (result.status === "rejected") throw result.reason;
    } else if (["physical", "logical", "upgrade"].includes(template)) {
        const net = await network();
        const source = await create("source", net, password, { server: true, logical: template === "logical" });
        await waitReady(source);
        const physical = template === "physical";
        if (physical) {
            const reload = await execute(source, [
                "sh",
                "-ec",
                'echo "host replication postgres samenet scram-sha-256" >> "$PGDATA/pg_hba.conf"; pg_ctl -D "$PGDATA" reload',
            ]);
            if (!reload.ok) throw Error("Replication setup failed.");
        }
        const image = physical ? sourceImage : targetImage;
        const destination = await create("destination", net, password, { image, server: true, standby: physical });
        await waitReady(destination);
        const client = await create("client", net, password, {
            image,
            env: [
                ...env,
                "PGUSER=postgres",
                "PGDATABASE=postgres",
                "PGPASSWORD=" + password,
                "PGCONNECT_TIMEOUT=4",
                "MIGRATION_DRILL=disposable",
                "PGSERVICEFILE=/tmp/pg_service.conf",
            ],
        });
        if (physical) {
            await run(client, template, "drain");
            await docker("POST", "/containers/" + source + "/stop?t=8");
            if ((await docker("GET", "/containers/" + source + "/json")).State.Status !== "exited")
                throw Error("Fencing failed.");
            await run(client, template, "promote");
        } else await run(client, template);
    } else {
        const image = template === "compare" ? comparisonId : sourceImage;
        await run(await create("client", "none", password, { image, env }), template);
    }
    report.verified = verified(report);
    if (!report.verified) throw Error("Missing rehearsal checkpoints.");
}
