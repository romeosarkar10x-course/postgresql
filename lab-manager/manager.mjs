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
const seed = readFileSync(new URL("seed.sql", import.meta.url), "utf8");
const verify = readFileSync(new URL("verify.sql", import.meta.url), "utf8");
const labels = { "org.nightmarket.managed": "migration-v1", "org.nightmarket.namespace": namespace };
const prefix = "ledger-migration-" + namespace;
const filters = encodeURIComponent(JSON.stringify({ label: Object.entries(labels).map(([k, v]) => k + "=" + v) }));
const roles = { source: "postgres:17", destination: "postgres:18", client: "postgres:18" };
const owned = (item) => Object.entries(labels).every(([k, v]) => item.Labels?.[k] === v);

class DockerError extends Error {}
function docker(method, path, body, raw = false) {
    return new Promise((resolve, reject) => {
        const data = body && Buffer.from(JSON.stringify(body));
        const req = http.request(
            {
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
        req.setTimeout(20000, () => req.destroy(Error("Docker operation timed out.")));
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
    const containers = await docker("GET", "/containers/json?all=1&filters=" + filters);
    for (const container of containers) {
        const role = container.Labels?.["org.nightmarket.role"];
        if (owned(container) && Object.hasOwn(roles, role) && container.Names.includes("/" + prefix + "-" + role))
            await remove("/containers/" + container.Id + "?force=true&v=true");
    }
    const networks = await docker("GET", "/networks?filters=" + filters);
    for (const network of networks) {
        if (owned(network) && network.Name === prefix) await remove("/networks/" + network.Id);
    }
    needsCleanup = false;
    report?.close(reason);
}

async function execute(id, cmd) {
    const created = await docker("POST", "/containers/" + id + "/exec", {
        AttachStdout: true,
        AttachStderr: true,
        User: "postgres",
        Cmd: ["timeout", "12", ...cmd],
    });
    const path = "/exec/" + created.Id;
    const bytes = await docker("POST", path + "/start", { Detach: false, Tty: false }, true);
    // Non-TTY Docker exec frames carry a stream byte and a big-endian length.
    const chunks = [];
    for (let pos = 0; pos < bytes.length;) {
        if (pos + 8 > bytes.length) throw Error("Incomplete exec frame.");
        const end = pos + 8 + bytes.readUInt32BE(pos + 4);
        if (end > bytes.length) throw Error("Incomplete exec output.");
        chunks.push(bytes.subarray(pos + 8, end));
        pos = end;
    }
    const result = await docker("GET", path + "/json");
    return { ok: !result.Running && result.ExitCode === 0, output: Buffer.concat(chunks).toString("utf8").trim() };
}

async function create(role, network, password) {
    const client = role === "client";
    const pgVolume = role === "source" ? "/var/lib/postgresql/data" : "/var/lib/postgresql";
    const fs = "rw,nosuid,nodev,noexec,uid=999,gid=999,mode=0700,size=";
    const config = {
        Image: roles[role],
        User: "postgres",
        Hostname: role,
        Labels: { ...labels, "org.nightmarket.role": role },
        Env: client
            ? ["PGPASSWORD=" + password, "PGCONNECT_TIMEOUT=4", "HOME=/tmp", "PGOPTIONS=-c statement_timeout=7000"]
            : ["POSTGRES_DB=shop", "POSTGRES_PASSWORD=" + password, "POSTGRES_INITDB_ARGS=--auth-host=scram-sha-256"],
        ...(client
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
                  ],
              }),
        HostConfig: {
            NetworkMode: network,
            ReadonlyRootfs: true,
            CapDrop: ["ALL"],
            SecurityOpt: ["no-new-privileges:true"],
            NanoCpus: 1e9,
            Memory: (client ? 128 : 512) * 1024 * 1024,
            MemorySwap: (client ? 128 : 512) * 1024 * 1024,
            PidsLimit: 64,
            ShmSize: 32 * 1024 * 1024,
            LogConfig: { Type: "local", Config: { "max-size": "1m", "max-file": "2" } },
            Tmpfs: {
                [pgVolume]: fs + (client ? "1m" : "320m"),
                "/tmp": fs + "12m",
                ...(client ? { "/work": fs + "48m" } : { "/var/run/postgresql": fs + "4m" }),
            },
        },
        NetworkingConfig: { EndpointsConfig: { [network]: { Aliases: [role] } } },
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
    const price = randomInt(100, 8500);
    return (
        seed +
        `
        INSERT INTO customers(name,email)
        SELECT 'Visitor '||n, 'visitor-'||n||'@example.test' FROM generate_series(1,${count}) n;
        INSERT INTO orders(customer_id,status,total,placed_at)
        SELECT id, CASE id%3 WHEN 0 THEN 'pending' WHEN 1 THEN 'refunded' ELSE 'paid' END,
               (${price}+id)/100.0, timestamptz '2025-03-01 00:00+00' + id * interval '1 hour'
        FROM customers WHERE id>4;
        INSERT INTO order_items(order_id,product,units,unit_price)
        SELECT id,'Refill '||id,1,total FROM orders WHERE id>6;`
    );
}

async function version(id, major) {
    const result = await execute(id, [...psql, "SHOW server_version_num"]);
    if (!result.ok || !/^\d{6}$/.test(result.output) || Math.floor(Number(result.output) / 10000) !== major)
        throw Error("Unexpected PostgreSQL server version.");
    return major + "." + (Number(result.output) % 10000);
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
                missing.map((image) => "docker pull " + image).join(" && ") +
                " on the Docker host, then start again.",
        );
    const password = randomBytes(24).toString("hex");
    needsCleanup = true;
    const network = await docker("POST", "/networks/create", {
        Name: prefix,
        Driver: "bridge",
        Internal: true,
        Labels: labels,
    });
    const source = await create("source", network.Id, password);
    const destination = await create("destination", network.Id, password);
    const client = await create("client", network.Id, password);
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
        running: !!lab,
        retest: evidence?.retest ?? false,
        evidence,
        idleSeconds: lab ? Math.max(0, Math.ceil((lab.expires - Date.now()) / 1000)) : 0,
    };
}
async function dispatch(path, command) {
    await reconcile();
    if (path === "/status") return {};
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
    const args = parseCommand(command);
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
        !(req.method === "POST" && ["/start", "/stop", "/reset", "/retest", "/verify", "/command"].includes(path))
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
        if (
            !body ||
            typeof body !== "object" ||
            Array.isArray(body) ||
            Object.keys(body).some((k) => path !== "/command" || k !== "command")
        )
            throw new InputError("Unexpected request fields.");
        await serial(async () => {
            if (closing) return reply(503, { error: "Lab manager is stopping." });
            try {
                reply(200, await dispatch(path, body.command));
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
