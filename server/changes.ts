import type { Quest } from "../shared/contracts.ts";
import pg from "pg";
import { inspect } from "./sql.ts";
import { sandbox } from "./database.ts";

async function rejected(c: pg.Client, sql: string, state: string) {
    await c.query("SAVEPOINT probe");
    try {
        await c.query(sql);
        return false;
    } catch (e) {
        if (e instanceof pg.DatabaseError && e.code === state) return true;
        throw e;
    } finally {
        await c.query("ROLLBACK TO probe");
    }
}

async function check(c: pg.Client, id: string) {
    async function matches(sql: string) {
        return (await c.query("SELECT (" + sql + ") AS ok")).rows[0].ok === true;
    }
    if (
        !(await matches(
            "SELECT array_agg((id,revision,units)::text ORDER BY id,revision)=ARRAY['(2,1,5)','(2,2,15)','(2,3,12)','(5,1,7)'] FROM staging",
        ))
    )
        return "Preserve the incoming staging rows.";
    const tables = id === "bin-design" ? "{bins,staging,stock}" : "{staging,stock}";
    if (
        !(await matches(
            `SELECT array_agg(relname::text ORDER BY relname)='${tables}' FROM pg_class WHERE relnamespace=current_schema()::regnamespace AND relkind IN ('r','p','v','m','S')`,
        ))
    )
        return "Only create the requested table. Keep stock and staging.";
    if (
        !(await matches(
            "SELECT count(*)=2 FROM pg_constraint WHERE conrelid IN ('stock'::regclass,'staging'::regclass) AND contype='p'",
        ))
    )
        return "Keep both original primary keys.";
    if (id === "stock-floor") {
        if (!(await rejected(c, "INSERT INTO stock VALUES (52,-1)", "23514")))
            return "Add and validate a CHECK rejecting even -1.";
        if (
            !(await matches(
                "SELECT array_agg((id,units)::text ORDER BY id)=ARRAY['(1,0)','(2,9)','(3,0)','(4,0)'] FROM stock",
            ))
        )
            return "Repair negative units without losing or changing other stock.";
        if (
            !(await matches(
                "EXISTS(SELECT FROM pg_constraint WHERE conrelid='stock'::regclass AND contype='c' AND convalidated)",
            ))
        )
            return "Add and validate a CHECK on stock.";
        if (!(await rejected(c, "INSERT INTO stock VALUES (50,-3)", "23514")))
            return "A future negative stock level was accepted.";
        await c.query("INSERT INTO stock VALUES(50,0),(51,25)");
    } else if (id === "stock-import") {
        if (
            !(await matches(
                "SELECT array_agg((id,units)::text ORDER BY id)=ARRAY['(1,-2)','(2,12)','(3,0)','(4,-9)','(5,7)'] FROM stock",
            ))
        )
            return "Keep untouched bins and apply only the latest version per incoming bin, even on replay.";
    } else if (id === "bin-design") {
        if (
            !(await matches("SELECT count(*)=0 FROM bins")) ||
            !(await matches(
                "SELECT array_agg(attname::text||':'||atttypid::regtype::text ORDER BY attname)=ARRAY['slot:integer','zone:text'] FROM pg_attribute WHERE attrelid='bins'::regclass AND attnum>0 AND NOT attisdropped",
            ))
        )
            return "Create empty bins with exactly zone text and slot integer.";
        if (!(await matches("EXISTS(SELECT FROM pg_constraint WHERE conrelid='bins'::regclass AND contype='p')")))
            return "Define a primary key on bins.";
        await c.query("INSERT INTO bins(zone,slot) VALUES ('A',1),('B',1),('A',2)");
        if (!(await rejected(c, "INSERT INTO bins(zone,slot) VALUES('A',1)", "23505")))
            return "Duplicate bin accepted.";
        for (const values of ["NULL,1", "'A',NULL"])
            if (!(await rejected(c, "INSERT INTO bins(zone,slot) VALUES(" + values + ")", "23502")))
                return "Both key columns must reject NULL.";
        if (
            !(await rejected(c, "INSERT INTO bins(zone,slot) VALUES('A',0)", "23514")) ||
            !(await rejected(c, "INSERT INTO bins(zone,slot) VALUES('A',-1)", "23514"))
        )
            return "Reject nonpositive slots.";
        if (
            !(await matches(
                "SELECT array_agg((id,units)::text ORDER BY id)=ARRAY['(1,-2)','(2,9)','(3,0)','(4,-9)'] FROM stock",
            ))
        )
            return "Leave stock unchanged.";
    } else throw Error("Missing assessment.");
    return null;
}

// Compare a submission and the reference from identical starting rows. DML cannot
// change the schema, and each replay rolls back before the next fixture is loaded.
async function gradeWrite(q: Quest, parts: ReturnType<typeof inspect>) {
    if (parts.some((p) => !["InsertStmt", "UpdateStmt", "DeleteStmt", "MergeStmt"].includes(p.kind)))
        return "Submit only data changes. Keep the stockroom schema intact.";
    return sandbox(async (c) => {
        async function run(script: ReturnType<typeof inspect>) {
            await c.query("SAVEPOINT inventory");
            const receipts: string[] = [];
            for (const part of script) {
                const result = await c.query({ text: part.sql, rowMode: "array" });
                if (result.fields.length)
                    receipts.push(
                        JSON.stringify([
                            result.fields.map((f) => f.name),
                            result.rows.map((row) => JSON.stringify(row)).sort(),
                        ]),
                    );
            }
            const stock = (await c.query("SELECT * FROM stock ORDER BY id")).rows;
            const staging = (await c.query("SELECT * FROM staging ORDER BY id,revision")).rows;
            await c.query("ROLLBACK TO inventory; RELEASE inventory");
            return { stock, staging, receipts };
        }
        for (const fixture of ["Visible", "Hidden"]) {
            if (fixture === "Hidden")
                await c.query(`UPDATE stock SET units=2 WHERE id=2;
                INSERT INTO stock VALUES(4,-9),(6,4),(7,22),(8,0),(13,8),(14,-9),(15,2);
                INSERT INTO staging VALUES(4,1,2),(4,2,0),(6,3,9),(6,5,3),(9,2,-4),(9,4,6),(10,1,0),(13,1,8),(11,1,-3),(11,2,3),(12,1,0),(12,2,2),(12,3,-2),
                (8,1,0),(15,1,-2),(16,1,14),(16,2,7)`);
            const expected = await run(inspect(q.solution, true));
            // A half-credit on each call reaches the expected total only after replay.
            const attempts = q.id === "replay-credit" ? [parts, [...parts, ...parts]] : [parts];
            for (const attempt of attempts) {
                const actual = await run(attempt);
                for (const key of ["stock", "staging", "receipts"] as const) {
                    if (key === "receipts" && !expected.receipts.length) continue;
                    if (JSON.stringify(expected[key]) !== JSON.stringify(actual[key])) {
                        if (key === "receipts")
                            return fixture + " fixture • Check the RETURNING column names, values and affected rows.";
                        const rows = expected[key];
                        const index = rows.findIndex(
                            (row, i) => JSON.stringify(actual[key][i]) !== JSON.stringify(row),
                        );
                        return (
                            fixture +
                            " fixture • Check " +
                            key +
                            " in key order. " +
                            (index < 0
                                ? "Unexpected extra rows."
                                : "First expected difference at " + JSON.stringify(rows[index]) + ".")
                        );
                    }
                }
            }
        }
        return null;
    });
}

export async function gradeChange(q: Quest, sql: string) {
    const { id } = q;
    try {
        const parts = inspect(sql, true);
        if (
            parts.length > 10 ||
            parts.some(
                (p) =>
                    !["InsertStmt", "UpdateStmt", "DeleteStmt", "MergeStmt", "CreateStmt", "AlterTableStmt"].includes(
                        p.kind,
                    ),
            )
        )
            return "Submit up to ten table or data changes. SELECT output cannot demonstrate a migration.";
        if (q.area === "Writes" && id !== "stock-import") return await gradeWrite(q, parts);
        return await sandbox(async (c) => {
            await c.query("INSERT INTO stock VALUES(4,-9); INSERT INTO staging VALUES(2,2,15)");
            for (let i = 0; i < (id === "stock-import" ? 2 : 1); i++) {
                for (const [index, part] of parts.entries()) await c.query({ text: part.sql, name: "change" + index });
                const error = await check(c, id);
                if (error) return error;
            }
            return null;
        });
    } catch (e) {
        return e instanceof Error ? e.message : "Change failed.";
    }
}
