import { programUrl } from "./program-url.ts";
import { createHash, randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import pg from "pg";
import { parse as parseArray } from "postgres-array";
import { LabError } from "./sql.ts";

type Dataset = "market" | "ticketing" | "transfer" | "stock";
export function lab(id: string, dataset: Dataset = "market") {
    const schema =
        (dataset === "transfer" ? "ledger_transfer_q_" : "ledger_q_") +
        createHash("sha256").update(id).digest("hex").slice(0, 14);
    return { schema, dataset, ready: false, scale: null as string | null };
}
export type Lab = ReturnType<typeof lab>;
function fixtures(dataset: Exclude<Dataset, "stock">) {
    const prefix =
        dataset === "market" ? "ledger_grade_" : dataset === "transfer" ? "ledger_transfer_" : "ledger_ticket_";
    return {
        visible: { schema: prefix + "visible", dataset, ready: false, scale: null },
        hidden: { schema: prefix + "hidden", dataset, ready: false, scale: null },
    };
}
const graders = { market: fixtures("market"), ticketing: fixtures("ticketing"), transfer: fixtures("transfer") };
const passwords = new Map<string, string>();
function credentials(schema: string) {
    if (!passwords.has(schema)) passwords.set(schema, randomBytes(32).toString("hex"));
    return { user: schema + "_user", password: passwords.get(schema)! };
}
function url() {
    return new URL(process.env.DATABASE_URL!);
}
export function config({ schema }: Lab, label: string, readonly = false): pg.ClientConfig {
    const db = url();
    return {
        host: db.hostname,
        port: Number(db.port || 5432),
        database: decodeURIComponent(db.pathname.slice(1)),
        ...credentials(schema),
        application_name: "Ledger " + label,
        connectionTimeoutMillis: 5000,
        options:
            `-c search_path=${schema},public -c timezone=UTC -c statement_timeout=8000 -c lock_timeout=2500 -c idle_in_transaction_session_timeout=900000 -c work_mem=4MB` +
            (readonly ? " -c default_transaction_read_only=on" : ""),
    };
}
async function admin(work: (client: pg.Client, database: string) => Promise<void>) {
    const client = new pg.Client({
        connectionString: url().href,
        application_name: "ledger setup",
        connectionTimeoutMillis: 6000,
    });
    try {
        await client.connect();
        await client.query("BEGIN; SET LOCAL search_path=pg_catalog");
        await work(client, pg.escapeIdentifier(client.database!));
        await client.query("COMMIT");
    } finally {
        await client.end();
    }
}
export async function serverVersion(program: boolean) {
    const connectionString = program ? programUrl() : process.env.DATABASE_URL;
    if (!connectionString) return null;
    const client = new pg.Client({ connectionString, connectionTimeoutMillis: 4000 });
    try {
        await client.connect();
        const result = await client.query<{ server_version: string }>("SHOW server_version");
        return result.rows[0]!.server_version.split(" ")[0];
    } finally {
        await client.end();
    }
}
export async function setup() {
    await admin(async (c, db) => {
        await c.query(`REVOKE CREATE,TEMP ON DATABASE ${db} FROM PUBLIC;
 REVOKE CREATE ON SCHEMA public FROM PUBLIC;
 CREATE EXTENSION IF NOT EXISTS pg_stat_statements WITH SCHEMA public`);
    });
    for (const { visible, hidden } of Object.values(graders)) {
        await prepare(visible, "small", true);
        await prepare(hidden, "hidden", true);
    }
}
export async function prepare(ws: Lab, reset?: "small" | "large" | "hidden", readonly = false) {
    if (ws.ready && !reset) return;
    let created = false;
    const { schema } = ws;
    const { user, password } = credentials(schema);
    await admin(async (c, db) => {
        if (!(await c.query("SELECT 1 FROM pg_roles WHERE rolname=$1", [user])).rowCount)
            await c.query(`CREATE ROLE ${user} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT`);
        if (!ws.ready) await c.query(`ALTER ROLE ${user} PASSWORD '${password}'`);
        if (reset) await c.query(`DROP SCHEMA IF EXISTS ${schema} CASCADE`);
        if ((await c.query("SELECT 1 FROM pg_namespace WHERE nspname=$1", [schema])).rowCount) return;
        created = true;
        await c.query(`CREATE SCHEMA ${schema}; GRANT USAGE ON SCHEMA ${schema} TO ${user}`);
        if (!readonly)
            await c.query(
                `GRANT CREATE ON SCHEMA ${schema} TO ${user}; GRANT TEMP ON DATABASE ${db} TO ${user}; SET LOCAL ROLE ${user}`,
            );
        await c.query(`SET LOCAL search_path TO ${schema},public`);
        for (const file of ["seed", reset === "large" ? "scale" : reset === "hidden" ? "hidden" : null]) {
            if (file)
                await c.query(
                    readFileSync((ws.dataset === "market" ? "db/" : "db/" + ws.dataset + "/") + file + ".sql", "utf8"),
                );
        }
        if (readonly) await c.query(`GRANT SELECT ON ALL TABLES IN SCHEMA ${schema} TO ${user}`);
    });
    if (created) ws.scale = reset ?? "small";
    ws.ready = true;
}
// PostgreSQL numeric and JSON values can exceed JavaScript's safe integer range.
// Compare significant digits and powers of ten without converting through Number.
function decimal(text: string) {
    const match = /^(-?)(\d+)(?:\.(\d+))?(?:e([+-]?\d+))?$/i.exec(text);
    if (!match) return text;
    const fraction = match[3] ?? "";
    const digits = (match[2] + fraction).replace(/^0+/, "");
    if (!digits) return "0";
    const significant = digits.replace(/0+$/, "");
    const power = BigInt(match[4] ?? "0") + BigInt(digits.length - significant.length - fraction.length);
    return match[1] + significant + (power ? "e" + power : "");
}
const numeric = new Set([20, 21, 23, 700, 701, 1700]);
const numericArrays = new Set([1005, 1007, 1016, 1021, 1022, 1231]);
export function value(text: string | null, oid: number) {
    if (text === null) return null;
    if (numeric.has(oid)) return ["number", decimal(text)];
    if (numericArrays.has(oid)) return ["numbers", parseArray(text, decimal)];
    if ([114, 3802].includes(oid))
        return [
            "json",
            JSON.parse(text, (_key, v: unknown, context?: { source?: string }) => {
                if (typeof v === "number") return ["number", decimal(context?.source ?? String(v))];
                if (Array.isArray(v)) return ["array", v];
                if (v && typeof v === "object")
                    return [
                        "object",
                        Object.keys(v)
                            .sort()
                            .map((k) => [k, Reflect.get(v, k)]),
                    ];
                return v;
            }),
        ];
    if ([25, 1042, 1043].includes(oid)) return text;
    // Raw PostgreSQL text preserves sub-millisecond timestamps, NULLs and array order.
    return [oid, text];
}
async function assess(ws: Lab, solution: string, sql: string) {
    const c = new pg.Client(config(ws, "assessment", true));
    try {
        await c.connect();
        await c.query("BEGIN READ ONLY");
        async function read(query: string) {
            await c.query("DECLARE assessment NO SCROLL CURSOR FOR " + query);
            const result = await c.query<(string | null)[]>({
                text: "FETCH 100001 FROM assessment",
                rowMode: "array",
                types: { getTypeParser: () => String },
            });
            await c.query("CLOSE assessment");
            if (result.rows.length > 100000)
                throw new LabError("The submitted result exceeds the assessment row limit.");
            return {
                columns: result.fields.map((f) => f.name),
                rows: result.rows.map((row) =>
                    JSON.stringify(row.map((v, i) => value(v, result.fields[i]!.dataTypeID))),
                ),
            };
        }
        return [await read(solution), await read(sql)] as const;
    } finally {
        await c.end();
    }
}
export async function gradeResult(solution: string, sql: string, ordered: boolean, dataset: Dataset = "market") {
    if (dataset === "stock") throw new LabError("Use a change assessment for stock.");
    const { visible, hidden } = graders[dataset];
    for (const [name, ws] of [
        ["Visible", visible],
        ["Hidden", hidden],
    ] as const) {
        const [expected, actual] = await assess(ws, solution, sql);
        if (JSON.stringify(expected.columns) !== JSON.stringify(actual.columns))
            return "Expected columns " + expected.columns.join(", ") + ". Received " + actual.columns.join(", ") + ".";
        const delta = new Map<string, number>();
        for (const row of expected.rows) delta.set(row, (delta.get(row) ?? 0) + 1);
        for (const row of actual.rows) delta.set(row, (delta.get(row) ?? 0) - 1);
        for (const [row, count] of delta)
            if (count)
                return `${name} fixture expected ${expected.rows.length} rows and received ${actual.rows.length}. ${count > 0 ? "Missing" : "Unexpected"} row ${row.slice(0, 1000)} (${Math.abs(count)} occurrence(s)).`;
        if (ordered && actual.rows.some((row, i) => row !== expected.rows[i]))
            return `Rows match on the ${name} fixture. Check the requested sort order and tie-breaker.`;
    }
    return null;
}

// The login has no access to the learner schemas. Disconnect rolls back even a failed or timed-out script.
export async function sandbox(work: (c: pg.Client) => Promise<string | null>) {
    const ws = lab(randomBytes(24).toString("hex"), "stock");
    const { schema } = ws;
    const { user, password } = credentials(schema);
    const c = new pg.Client(config(ws, "change assessment"));
    try {
        await admin(async (a) => {
            await a.query(
                `CREATE ROLE ${user} LOGIN NOINHERIT PASSWORD '${password}'; CREATE SCHEMA ${schema} AUTHORIZATION ${user}`,
            );
        });
        await c.connect();
        await c.query("BEGIN; SET LOCAL statement_timeout='2s'; SET LOCAL transaction_timeout='10s'");
        await c.query(readFileSync("db/stock/seed.sql", "utf8"));
        return await work(c);
    } finally {
        await c.end();
        passwords.delete(schema);
        await admin(async (a) => {
            await a.query(`DROP SCHEMA IF EXISTS ${schema} CASCADE; DROP ROLE IF EXISTS ${user}`);
        });
    }
}
