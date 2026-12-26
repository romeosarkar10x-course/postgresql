import { sourceRelease, targetRelease, comparisonImage, newAttempt, runAttempt, validateRun } from "./rehearse.mjs";
import { execFileSync } from "node:child_process";
import http from "node:http";
import { readFileSync } from "node:fs";
import { randomBytes, randomInt } from "node:crypto";
import { setTimeout as delay } from "node:timers/promises";
import { InputError, parseCommand } from "./commands.mjs";
import { Report } from "./evidence.mjs";

const namespace = process.env.LAB_NAMESPACE;
if (!/^[a-z0-9][a-z0-9_-]{0,47}$/.test(namespace ?? ""))
    throw Error("Set LAB_NAMESPACE to a unique lowercase lab name.");
const lifetime = Number(process.env.LAB_IDLE_SECONDS ?? 1800);
if (!Number.isSafeInteger(lifetime) || lifetime < 1 || lifetime > 86400) throw Error("Invalid LAB_IDLE_SECONDS.");
const rehearsalSeconds = Number(process.env.LAB_REHEARSAL_SECONDS ?? 90);
if (!Number.isSafeInteger(rehearsalSeconds) || rehearsalSeconds < 1 || rehearsalSeconds > 90)
    throw Error("Invalid LAB_REHEARSAL_SECONDS.");
const seed = readFileSync(new URL("seed.sql", import.meta.url), "utf8");
const checkout = readFileSync(new URL("checkout.sql", import.meta.url), "utf8");
const verify = readFileSync(new URL("verify.sql", import.meta.url), "utf8");
const labels = { "org.nightmarket.managed": "migration-v1", "org.nightmarket.namespace": namespace };
const prefix = "ledger-migration-" + namespace;
const filters = encodeURIComponent(JSON.stringify({ label: Object.entries(labels).map(([k, v]) => k + "=" + v) }));
const pinned = (release) => execFileSync("sh", ["../manual/postgres-image.sh", release], { encoding: "utf8" }).trim();
const sourceImage = pinned(sourceRelease);
const targetImage = pinned(targetRelease);
const roles = { source: sourceImage, destination: targetImage, client: targetImage };
const owned = (item) => Object.entries(labels).every(([k, v]) => item.Labels?.[k] === v);

let deadline;
let rehearsal;
class DockerError extends Error {}
function docker(method, path, body, raw = false) {
    return new Promise((resolve, reject) => {
        if (deadline && Date.now() >= deadline) throw Error("Rehearsal timed out.");
        const data = body && Buffer.from(JSON.stringify(body));
        const req = http.request(
            {
                signal: deadline ? AbortSignal.timeout(Math.max(1, deadline - Date.now())) : undefined,
                socketPath: "/var/run/docker.sock",
                path: "/v1.44" + path,
                method,
                headers: data ? { "Content-Type": "application/json", "Content-Length": data.length } : {},
            },
            (res) => {
                const parts = [];
                let bytes = 0;
                res.on("error", reject);
                res.on("data", (chunk) => {
                    bytes += chunk.length;
                    if (bytes > 2 * 1024 * 1024) res.destroy(Error("Docker response exceeded the lab limit."));
                    else parts.push(chunk);
                });
                res.on("end", () => {
                    const buffer = Buffer.concat(parts);
                    if (res.statusCode >= 400) {
                        const error = new DockerError(
                            "Docker " + method + " " + path.split("?")[0] + " returned " + res.statusCode,
                        );
                        error.status = res.statusCode;
                        reject(error);
                        return;
                    }
                    try {
                        resolve(raw ? buffer : buffer.length ? JSON.parse(buffer.toString()) : undefined);
                    } catch (e) {
                        reject(e);
                    }
                });
            },
        );
        req.on("error", reject);
        req.setTimeout(deadline ? 65000 : 20000, () => req.destroy(Error("Docker operation timed out.")));
        req.end(data);
    });
}
async function remove(path) {
    try {
        await docker("DELETE", path);
    } catch (e) {
        if (e.status !== 404) throw e;
    }
}
let lab = null;
// Only the latest report survives cleanup. Lab credentials and fixture data do not.
let report;
let previousSize;
let needsCleanup = true;
async function cleanup(reason = "Lab resources removed") {
    lab = null;
    needsCleanup = true;
    const removed = [];
    const containers = await docker("GET", "/containers/json?all=1&filters=" + filters);
    for (const container of containers) {
        const role = container.Labels?.["org.nightmarket.role"];
        if (
            owned(container) &&
            (Object.hasOwn(roles, role) || ["physical", "logical", "keeper", "custodian"].includes(role)) &&
            container.Names.includes("/" + prefix + "-" + role)
        ) {
            await remove("/containers/" + container.Id + "?force=true&v=true");
            removed.push("Removed " + role + " container and temporary files");
        }
    }
    const networks = await docker("GET", "/networks?filters=" + filters);
    for (const network of networks) {
        if (owned(network) && network.Name === prefix) {
            await remove("/networks/" + network.Id);
            removed.push("Removed private network");
        }
    }
    const storage = await docker("GET", "/volumes?filters=" + filters);
    for (const item of storage.Volumes ?? []) {
        if (owned(item) && ["offsite", "escrow"].some((role) => item.Name === prefix + "-" + role)) {
            await remove("/volumes/" + item.Name);
            removed.push("Removed " + item.Name.slice(prefix.length + 1) + " volume");
        }
    }
    needsCleanup = false;
    if (rehearsal && !rehearsal.cleanedUp) {
        rehearsal.cleanup.push(...removed);
        rehearsal.cleanedUp = true;
        rehearsal.finishedAt = new Date().toISOString();
    }
    report?.close(reason);
}

async function execute(id, cmd, timeout = 12, stdoutOnly = false) {
    const created = await docker("POST", "/containers/" + id + "/exec", {
        AttachStdout: true,
        AttachStderr: true,
        User: "postgres",
        Cmd: ["timeout", String(timeout), ...cmd],
    });
    const path = "/exec/" + created.Id;
    const bytes = await docker("POST", path + "/start", { Detach: false, Tty: false }, true);
    // Non-TTY Docker exec frames carry a stream byte and a big-endian length.
    const chunks = [];
    for (let pos = 0; pos < bytes.length;) {
        if (pos + 8 > bytes.length) throw Error("Incomplete exec frame.");
        const end = pos + 8 + bytes.readUInt32BE(pos + 4);
        if (end > bytes.length) throw Error("Incomplete exec output.");
        if (!stdoutOnly || bytes[pos] === 1) chunks.push(bytes.subarray(pos + 8, end));
        pos = end;
    }
    const result = await docker("GET", path + "/json");
    return { ok: !result.Running && result.ExitCode === 0, output: Buffer.concat(chunks).toString("utf8").trim() };
}

async function create(role, network, password, drill) {
    const client = drill ? !drill.server : role === "client";
    const image = drill ? (drill.image ?? sourceImage) : roles[role];
    const pgVolume = image === sourceImage ? "/var/lib/postgresql/data" : "/var/lib/postgresql";
    const fs = "rw,nosuid,nodev,noexec,uid=999,gid=999,mode=0700,size=";
    const memory = (drill && network === "none" ? 1280 : client ? 128 : 512) * 1024 * 1024;
    const config = {
        Image: image,
        User: "postgres",
        Hostname: role,
        Labels: { ...labels, "org.nightmarket.role": role },
        Env:
            drill?.env ??
            (drill?.standby
                ? ["PGPASSWORD=" + password]
                : client
                  ? [
                        "PGPASSWORD=" + password,
                        "PGCONNECT_TIMEOUT=4",
                        "HOME=/tmp",
                        "PGOPTIONS=-c statement_timeout=7000",
                    ]
                  : [
                        "POSTGRES_DB=" + (drill ? "postgres" : "shop"),
                        "POSTGRES_PASSWORD=" + password,
                        "POSTGRES_INITDB_ARGS=--auth-host=scram-sha-256",
                    ]),
        ...(drill?.standby
            ? {
                  Entrypoint: ["sh", "-ec"],
                  Cmd: [
                      'pg_basebackup -w -h source -U postgres -D "$PGDATA" -X stream -R --checkpoint=fast; exec postgres -D "$PGDATA"',
                  ],
              }
            : client
              ? { Entrypoint: ["sleep"], Cmd: ["infinity"], WorkingDir: "/work" }
              : {
                    Cmd: [
                        "postgres",
                        "-c",
                        "shared_buffers=32MB",
                        "-c",
                        "max_connections=15",
                        "-c",
                        "max_wal_size=128MB",
                        "-c",
                        "min_wal_size=32MB",
                        ...(drill?.logical ? ["-c", "wal_level=logical"] : []),
                    ],
                }),
        HostConfig: {
            NetworkMode: network,
            ReadonlyRootfs: true,
            CapDrop: ["ALL"],
            SecurityOpt: ["no-new-privileges:true"],
            NanoCpus: 1e9,
            Memory: memory,
            MemorySwap: memory,
            PidsLimit: 64,
            ShmSize: 32 * 1024 * 1024,
            LogConfig: { Type: "local", Config: { "max-size": "1m", "max-file": "2" } },
            Mounts: drill?.mounts,
            Tmpfs: {
                ...(drill?.mounts ? {} : { [pgVolume]: fs + (client ? "1m" : "320m") }),
                "/tmp": fs + (network === "none" ? "1024m" : "12m"),
                ...(client ? { "/work": fs + "48m" } : { "/var/run/postgresql": fs + "4m" }),
            },
        },
        NetworkingConfig: network === "none" ? undefined : { EndpointsConfig: { [network]: { Aliases: [role] } } },
    };
    const { Id } = await docker("POST", "/containers/create?name=" + prefix + "-" + role, config);
    await docker("POST", "/containers/" + Id + "/start");
    return Id;
}

const psql = ["psql", "-X", "-w", "-U", "postgres", "-d", "shop", "-v", "ON_ERROR_STOP=1", "-At", "-c"];
async function snapshot(id) {
    const result = await execute(id, [...psql, verify]);
    return result.ok ? JSON.parse(result.output) : null;
}
async function waitReady(id) {
    for (let i = 0; i < 50; i++) {
        if ((await execute(id, ["pg_isready", "-q", "-h", "127.0.0.1", "-U", "postgres", "-d", "shop"])).ok) return;
        await delay(300);
    }
    throw Error("Database startup timed out.");
}
function touch() {
    lab.expires = Date.now() + lifetime * 1000;
}
function retestSeed() {
    // Every new customer has one order and one corresponding line. Only
    // manager-generated integers enter this SQL, never browser input.
    let count;
    do {
        count = randomInt(1, 19);
    } while (count === previousSize);
    previousSize = count;
    const price = 100 + count * 401;
    return (
        seed +
        `
        INSERT INTO customers(name,email)
        SELECT 'Visitor '||n, 'visitor-'||n||'@example.test' FROM generate_series(1,${count}) n;
        INSERT INTO orders(customer_id,status,total,placed_at)
        SELECT id, CASE id%3 WHEN 0 THEN 'pending' WHEN 1 THEN 'refunded' ELSE 'paid' END,
               (${price}+id)/100.0, timestamptz '2025-03-01 00:00+00' + id * interval '1 hour'
        FROM customers WHERE id>4 ORDER BY id;
        INSERT INTO order_items(order_id,product,units,unit_price)
        SELECT id,'Refill '||id,1,total FROM orders WHERE id>6 ORDER BY id;`
    );
}

async function version(id, major) {
    const result = await execute(id, [...psql, "SHOW server_version_num"]);
    if (!result.ok || !/^\d{6}$/.test(result.output) || Math.floor(Number(result.output) / 10000) !== major)
        throw Error("Unexpected PostgreSQL server version.");
    return major + "." + (Number(result.output) % 10000);
}

async function network() {
    const net = await docker("POST", "/networks/create", {
        Name: prefix,
        Driver: "bridge",
        Internal: true,
        Labels: labels,
    });
    return net.Id;
}
async function volume(role) {
    const Name = prefix + "-" + role;
    const size = role === "offsite" ? "128m" : "1m";
    const DriverOpts = {
        type: "tmpfs",
        device: "tmpfs",
        o: `size=${size},uid=999,gid=999,mode=0700,nosuid,nodev,noexec`,
    };
    const item = await docker("POST", "/volumes/create", { Name, Labels: labels, Driver: "local", DriverOpts });
    if (item.Driver !== "local" || Object.entries(DriverOpts).some(([key, value]) => item.Options?.[key] !== value))
        throw Error("Unexpected backup volume limits.");
    if (!owned(item) || item.Name !== Name) throw Error("Unexpected backup storage.");
    return Name;
}
async function start(retest) {
    const missing = [];
    for (const image of new Set(Object.values(roles))) {
        try {
            await docker("GET", "/images/" + image + "/json");
        } catch (e) {
            if (e.status !== 404) throw e;
            missing.push(image);
        }
    }
    if (missing.length)
        throw new InputError(
            "Missing lab images. Run " +
                missing.map((image) => "docker pull --platform linux/amd64 " + image).join(" && ") +
                " on the Docker host, then start again.",
        );
    const password = randomBytes(24).toString("hex");
    needsCleanup = true;
    const net = await network();
    const source = await create("source", net, password);
    const destination = await create("destination", net, password);
    const client = await create("client", net, password);
    await waitReady(source);
    await waitReady(destination);
    const sourceVersion = await version(source, 17);
    const destinationVersion = await version(destination, 18);
    if (!(await execute(source, [...psql, retest ? retestSeed() : seed])).ok) throw Error("Source seed failed.");
    const baseline = await snapshot(source);
    if (!baseline || !baseline.orders?.length) throw Error("Missing source baseline.");
    const rows = baseline.customers.length + baseline.orders.length + baseline.order_items.length;
    report = new Report(retest, sourceVersion, destinationVersion, rows);
    lab = { source, destination, client, baseline };
    touch();
    needsCleanup = false;
}
async function compare() {
    const matches = (actual, key) => JSON.stringify(actual?.[key]) === JSON.stringify(lab.baseline[key]);
    const source = await snapshot(lab.source);
    const keys = Object.keys(lab.baseline);
    if (!keys.every((key) => matches(source, key))) {
        report.verify(false, "Failed: source no longer matches the initial snapshot");
        return { passed: false, output: "The source has changed. Rebuild the lab and migrate the original records." };
    }
    report.record("Check source", "Original data and schema unchanged");
    const destination = await snapshot(lab.destination);
    if (!destination) {
        report.verify(false, "Failed: destination tables absent or unreadable");
        return { passed: false, output: "Restore all three tables into shop on destination before verifying." };
    }
    const failed = keys.filter((key) => !matches(destination, key));
    if (failed.length) {
        // The comparison keys come exclusively from the manager's fixed verify.sql.
        report.verify(false, "Failed: destination mismatch in " + failed.join(", "));
        return {
            passed: false,
            output:
                "Destination differs from the original source in " +
                failed.join(", ") +
                ". Check the archive and restore again.",
        };
    }
    if (!(await execute(lab.client, [...psql.slice(0, -1), "-h", "destination", "-c", checkout])).ok) {
        report.verify(false, "Failed: checkout probe");
        return { passed: false, output: "Destination failed the checkout write, validation or cascade check." };
    }
    report.record(
        "Destination client",
        "Checkout total, zero-unit rejection and cascading delete passed. Probe rolled back.",
    );
    const { rows } = report.snapshot();
    report.verify(true, "Passed: schema, keys, constraints, indexes, sequences and all " + rows + " rows match");
    return {
        passed: true,
        output:
            "Verified PostgreSQL 18 against the original PostgreSQL 17 schema, keys, constraints, indexes, identity sequences and all " +
            rows +
            " rows.",
    };
}

async function reconcile() {
    if (needsCleanup) await cleanup();
    if (lab && lab.expires <= Date.now()) await cleanup("Idle timeout: lab resources removed");
    if (lab) {
        const running = await docker("GET", "/containers/json?filters=" + filters);
        if (
            !Object.keys(roles).every((role) =>
                running.some((c) => owned(c) && c.Id === lab[role] && c.State === "running"),
            )
        )
            await cleanup("Container unavailable: remaining resources removed");
    }
}
function status() {
    const evidence = report?.snapshot();
    return {
        rehearsal,
        running: !!lab,
        retest: evidence?.retest ?? false,
        evidence,
        idleSeconds: lab ? Math.max(0, Math.ceil((lab.expires - Date.now()) / 1000)) : 0,
    };
}
async function dispatch(path, body) {
    await reconcile();
    if (path === "/status") return {};
    if (path === "/rehearse") {
        if (lab) throw new InputError("Stop the migration lab before running a rehearsal.");
        let comparisonId;
        if (body.template === "compare") {
            try {
                comparisonId = (await docker("GET", "/images/" + comparisonImage + "/json")).Id;
            } catch (e) {
                if (e.status === 404)
                    throw new InputError(
                        "Build the comparison image with docker build --network none -t ledger-compare:17-18 - < fieldwork/compare.Dockerfile",
                    );
                throw e;
            }
        }
        rehearsal = newAttempt(body);
        needsCleanup = true;
        deadline = Date.now() + rehearsalSeconds * 1000;
        try {
            await runAttempt(rehearsal, {
                create,
                execute,
                docker,
                remove,
                waitReady,
                network,
                volume,
                sourceImage,
                targetImage,
                comparisonId,
            });
        } catch (e) {
            console.error("Rehearsal failed", body.template, e.message);
            if (Date.now() >= deadline || e.name === "AbortError") return { error: "Rehearsal timed out." };
            return { error: "Rehearsal failed or timed out. Check the local manager logs and required images." };
        } finally {
            deadline = undefined;
            await cleanup();
        }
        return {};
    }
    if (["/stop", "/reset", "/retest"].includes(path)) await cleanup();
    if (path === "/stop") return { output: "Lab stopped. All temporary databases and files were removed." };
    if (["/start", "/reset", "/retest"].includes(path)) {
        if (!lab) await start(path === "/retest");
        touch();
        return { output: "PostgreSQL 17 source and PostgreSQL 18 destination are ready. Use database shop." };
    }
    if (!lab) throw new InputError("Start the migration lab first.");
    if (path === "/verify") {
        const result = await compare();
        touch();
        return result;
    }
    const args = parseCommand(body.command);
    let result;
    try {
        result = await execute(lab.client, args);
    } finally {
        // A failed restore may have changed part of the destination.
        report.command(args, result?.ok ?? false);
    }
    touch();
    const output = result.output.slice(0, 32000);
    if (!result.ok) return { error: output || "The command failed or timed out." };
    return { output: output || (args[0] === "pg_dump" ? "Created shop.dump." : "Command completed.") };
}

let pending = Promise.resolve();
let closing = false;
function serial(task) {
    const done = pending.then(task);
    pending = done.catch(() => {});
    return done;
}
async function shutdownLab() {
    for (let i = 0; i < 3; i++) {
        try {
            await cleanup();
            return;
        } catch (e) {
            console.error("Cleanup failed", e.message);
            await delay(300);
        }
    }
}
const server = http.createServer(async (req, res) => {
    const reply = (code, data) => {
        if (code === 400 && lab && req.url === "/command")
            report.record("Invalid command", "Rejected by command policy");
        res.writeHead(code, { "Content-Type": "application/json", "Cache-Control": "no-store" });
        res.end(JSON.stringify({ ...status(), ...data }));
    };
    const path = req.url;
    if (closing) return reply(503, { error: "Lab manager is stopping." });
    if (
        !(req.method === "GET" && path === "/status") &&
        !(
            req.method === "POST" &&
            ["/start", "/stop", "/reset", "/retest", "/verify", "/command", "/rehearse"].includes(path)
        )
    )
        return reply(404, { error: "Unknown lab action." });
    try {
        let data = "";
        req.setEncoding("utf8");
        for await (const chunk of req) {
            data += chunk;
            if (data.length > 4096) throw new InputError("Request is too large.");
        }
        const body = data ? JSON.parse(data) : {};
        if (path === "/rehearse") validateRun(body);
        else if (
            !body ||
            typeof body !== "object" ||
            Array.isArray(body) ||
            Object.keys(body).some((k) => path !== "/command" || k !== "command")
        )
            throw new InputError("Unexpected request fields.");
        await serial(async () => {
            if (closing) return reply(503, { error: "Lab manager is stopping." });
            try {
                reply(200, await dispatch(path, body));
            } catch (e) {
                if (e instanceof InputError) return reply(400, { error: e.message });
                if (lab) report.record("Lab operation", "Failed: Docker unavailable");
                console.error("Lab operation failed", e.message);
                await shutdownLab();
                reply(503, {
                    error: "Docker lab unavailable. Check the manager logs, Docker socket and available memory, then start again.",
                });
            }
        });
    } catch (e) {
        reply(400, { error: e instanceof InputError ? e.message : "Invalid JSON request." });
    }
});
server.requestTimeout = 10000;
server.headersTimeout = 8000;
await cleanup();
const timer = setInterval(
    () => {
        if (!lab && !needsCleanup) return;
        void serial(async () => {
            try {
                await reconcile();
            } catch (e) {
                console.error("Lab health check failed", e.message);
                await shutdownLab();
            }
        });
    },
    Math.min(lifetime * 1000, 5000),
);
function shutdown() {
    if (closing) return;
    closing = true;
    clearInterval(timer);
    server.close();
    void serial(shutdownLab).then(() => process.exit(needsCleanup ? 1 : 0));
}
process.on("SIGTERM", shutdown);
process.on("SIGINT", shutdown);
server.listen(9000, "0.0.0.0");
