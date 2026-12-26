const assert = require("node:assert/strict");
const { randomBytes } = require("node:crypto");
const { readFileSync, writeFileSync, renameSync } = require("node:fs");
const { createServer, request } = require("node:https");
const { spawnSync } = require("node:child_process");
const { once } = require("node:events");

const [subject, scope] = process.argv.slice(2);
const role = process.env.PGUSER;
const issuer = "https://127.0.0.1:8443";
const cert = readFileSync("cert");
const secret = randomBytes(24).toString("hex");
const basic = "Basic " + Buffer.from("ledger:" + secret).toString("base64");

// This issuer grants two resources and two scopes to the synthetic client.
// Only the database validator decides which of those grants it accepts.
const server = createServer({ cert, key: readFileSync("key") }, async (req, res) => {
    res.setHeader("Content-Type", "application/json");
    res.setHeader("Cache-Control", "no-store");
    if (req.headers.authorization !== basic) {
        res.writeHead(401, { "WWW-Authenticate": 'Basic realm="ledger"' });
        return res.end(JSON.stringify({ error: "invalid_client" }));
    }
    let body = "";
    for await (const part of req) body += part;
    const form = new URLSearchParams(body);
    const audience = form.get("audience");
    const granted = form.get("scope");
    if (
        req.method !== "POST" ||
        req.url !== "/token" ||
        form.get("grant_type") !== "client_credentials" ||
        !["postgres", "reports"].includes(audience) ||
        ![scope, "audit"].includes(granted)
    ) {
        res.writeHead(400);
        return res.end(JSON.stringify({ error: "invalid_request" }));
    }
    const token = randomBytes(32).toString("hex");
    const expiry = Math.floor(Date.now() / 1000) + 120;
    writeFileSync("data/grant", [token, issuer, subject, audience, granted, expiry].join(" "));
    console.log("Issued", subject, audience, granted);
    res.end(JSON.stringify({ access_token: token, token_type: "Bearer", expires_in: 120, scope: granted }));
});

function acquire(audience = "postgres", requested = scope, auth = basic) {
    return new Promise((resolve, reject) => {
        const req = request(
            issuer + "/token",
            {
                ca: cert,
                method: "POST",
                agent: false,
                headers: { Authorization: auth, "Content-Type": "application/x-www-form-urlencoded" },
            },
            async (res) => {
                let body = "";
                for await (const chunk of res) body += chunk;
                const data = JSON.parse(body);
                if (res.statusCode !== 200) return reject(new Error(res.statusCode + " " + data.error));
                assert.equal(data.token_type, "Bearer");
                assert.equal(data.scope, requested);
                assert.match(data.access_token, /^[0-9a-f]{64}$/);
                resolve(data.access_token);
            },
        );
        req.on("error", reject);
        req.end(new URLSearchParams({ grant_type: "client_credentials", scope: requested, audience }).toString());
    });
}

function login(input, denial) {
    const offset = readFileSync("log").length;
    const { status, stdout, stderr } = spawnSync("issuer_login", { input, encoding: "utf8" });
    const log = readFileSync("log").subarray(offset).toString();
    const marker = denial || `registry accepted ${subject} for ${scope}`;
    assert.ok(log.includes(marker), log);
    assert.equal(status, denial ? 1 : 0, stderr);
    if (denial) {
        assert.match(stderr, /OAuth bearer authentication failed/);
        console.log("Rejected", marker);
    } else {
        assert.equal(stdout.trim(), role + "|oauth:" + subject);
        console.log("Connected", stdout.trim());
    }
}

async function run() {
    server.listen(8443, "127.0.0.1");
    await once(server, "listening");
    await assert.rejects(acquire("postgres", scope, "Basic Zm9vOmJhcg=="), /401 invalid_client/);
    console.log("Issuer rejected invalid client");
    login(await acquire());
    login(await acquire("reports"), "registry denied wrong audience");
    login(await acquire("postgres", "audit"), "registry denied wrong scope");
    const cached = await acquire();
    login(cached);
    server.close();
    await once(server, "close");
    await assert.rejects(acquire(), { code: "ECONNREFUSED" });
    console.log("Issuer offline ECONNREFUSED");
    login(cached);
    renameSync("data/grant", "held");
    login(cached, "registry unavailable");
    renameSync("held", "data/grant");
    login(cached);
}

run().finally(() => server.close());
