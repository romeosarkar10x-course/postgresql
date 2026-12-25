import { programUrl } from "./program-url.ts";
import { randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import JSON5 from "json5";
import pg from "pg";
import { z } from "zod";
import { parseSync, loadModule } from "pgsql-parser";

await loadModule();
const text = z.string().min(1);
const program = z
    .object({
        kind: z.enum(["routine", "modeling", "plans", "transactions", "operations", "writes"]).default("routine"),
        difficulty: z.enum(["Debug", "Independent", "Transfer"]).default("Independent"),
        starter: text.optional(),
        peerSetup: text.optional(),
        title: text,
        task: text,
        solution: text,
        review: text,
        hints: z.array(text).min(2),
        setup: z.string(),
        checks: z
            .array(
                z.object({
                    label: text,
                    sql: text,
                    peer: z.boolean().optional(),
                    rerun: z.boolean().optional(),
                    notifications: z.array(z.string()).optional(),
                }),
            )
            .min(3),
    })
    .strict();

export function readProgram(root: string, id: string) {
    return program.parse(JSON5.parse(readFileSync(join(root, "programs", id + ".json5"), "utf8")));
}

const declarations = new Set(["CreateFunctionStmt", "CreateTrigStmt", "GrantStmt", "AlterFunctionStmt"]);
const ddl = new Set([
    "CreateStmt",
    "AlterTableStmt",
    "CreateSchemaStmt",
    "CreateDomainStmt",
    "CreateEnumStmt",
    "CreateSeqStmt",
    "ViewStmt",
    "CreateTableAsStmt",
    "IndexStmt",
    "CreateStatsStmt",
    "VacuumStmt",
    "CompositeTypeStmt",
]);
const allowed = {
    routine: declarations,
    writes: new Set(["InsertStmt", "UpdateStmt", "DeleteStmt", "MergeStmt", "SelectStmt"]),
    modeling: ddl,
    plans: new Set(["IndexStmt", "CreateStatsStmt", "VacuumStmt", "AlterTableStmt"]),
    transactions: new Set([
        "TransactionStmt",
        "LockStmt",
        "SelectStmt",
        "UpdateStmt",
        "InsertStmt",
        "DeleteStmt",
        "VariableSetStmt",
    ]),
    operations: new Set([
        "AlterTableStmt",
        "CreatePolicyStmt",
        "GrantStmt",
        "ViewStmt",
        "VacuumStmt",
        "AlterDefaultPrivilegesStmt",
        "CreateTableAsStmt",
        "RefreshMatViewStmt",
        "IndexStmt",
        "AlterSeqStmt",
        "SelectStmt",
        "UpdateStmt",
        "InsertStmt",
    ]),
};
export function validateProgram(sql: string, kind: keyof typeof allowed = "routine") {
    if (sql.length > 40000) throw Error("SQL exceeds 40,000 characters.");
    const statements = parseSync(sql).stmts ?? [];
    if (
        !statements.length ||
        statements.length > 12 ||
        statements.some(({ stmt }) => {
            if (!stmt || !allowed[kind].has(Object.keys(stmt)[0]!)) return true;
            if (kind === "routine" && "GrantStmt" in stmt)
                return !["OBJECT_FUNCTION", "OBJECT_PROCEDURE", "OBJECT_ROUTINE"].includes(
                    stmt.GrantStmt.objtype ?? "",
                );
            return false;
        })
    )
        throw Error(
            kind !== "routine"
                ? "Submit up to twelve SQL statements for this lab."
                : "Submit up to twelve function, procedure, trigger or routine privilege statements.",
        );
}

// Use a dedicated PostgreSQL instance. Admin connections never run learner code.
export async function gradeProgram(id: string, sql: string) {
    const url = programUrl();
    if (!url) return "The programming lab needs PROGRAM_DATABASE_URL. Start the full Docker Compose stack.";
    if (process.env.DATABASE_URL) {
        const main = new URL(process.env.DATABASE_URL);
        const programs = new URL(url);
        if (main.hostname === programs.hostname && (main.port || "5432") === (programs.port || "5432"))
            return "Use a separate PostgreSQL server for the programming lab.";
    }
    const { setup, checks, kind, peerSetup } = readProgram("content", id);
    try {
        validateProgram(sql, kind);
    } catch (error) {
        return error instanceof Error ? error.message : "Invalid definition.";
    }
    const name = "routine_" + randomBytes(12).toString("hex");
    const password = randomBytes(24).toString("hex");
    const admin = new pg.Client({ connectionString: url, connectionTimeoutMillis: 4000 });
    const target = new URL(url);
    target.username = name;
    target.password = password;
    target.pathname = "/" + name;
    const connect = () =>
        new pg.Client({
            connectionString: target.href,
            connectionTimeoutMillis: 4000,
            query_timeout: 6000,
            options:
                "-c search_path=counter,pg_catalog -c statement_timeout=2000 -c lock_timeout=1000 -c idle_in_transaction_session_timeout=5000",
        });
    const student = connect();
    const peer = peerSetup || checks.some((c) => c.peer) ? connect() : undefined;
    let stage = "Run the submission";
    let created = false;
    let role = false;
    await admin.connect();
    try {
        await admin.query(
            `CREATE ROLE ${name} LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE CONNECTION LIMIT ${peer ? 2 : 1} PASSWORD '${password}'`,
        );
        role = true;
        await admin.query(`CREATE DATABASE ${name} TEMPLATE template0`);
        created = true;
        await admin.query(
            `REVOKE ALL ON DATABASE ${name} FROM PUBLIC; GRANT CONNECT,CREATE,TEMP ON DATABASE ${name} TO ${name}`,
        );
        await student.connect();
        student.on("error", () => {});
        await student.query("CREATE SCHEMA counter");
        if (setup.trim()) await student.query(setup);
        if (peer) {
            peer.on("error", () => {});
            await peer.connect();
            if (peerSetup) await peer.query(peerSetup);
        }
        const messages: string[] = [];
        student.on("notification", (n) => messages.push(n.channel + ":" + (n.payload ?? "")));
        try {
            await student.query(sql);
            for (const check of checks) {
                stage = check.label;
                messages.length = 0;
                if (check.rerun) await student.query(sql);
                const results = await (check.peer ? peer! : student).query({ text: check.sql, rowMode: "array" });
                const result = Array.isArray(results) ? results.at(-1) : results;
                if (result?.rows.length !== 1 || result.rows[0]?.length !== 1 || result.rows[0][0] !== true)
                    return "Check failed. " + stage;
                if (check.notifications && JSON.stringify(messages) !== JSON.stringify(check.notifications))
                    return "Check notification delivery. " + stage;
            }
        } catch (error) {
            return stage + " — " + (error instanceof Error ? error.message.slice(0, 500) : "Execution failed.");
        }
        return null;
    } finally {
        try {
            await peer?.end();
            await student.end();
            if (created) await admin.query(`DROP DATABASE ${name} WITH (FORCE)`);
            if (role) await admin.query(`DROP ROLE ${name}`);
        } finally {
            await admin.end();
        }
    }
}
