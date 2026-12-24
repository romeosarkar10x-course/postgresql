import { parseSync, deparseSync, loadModule } from "pgsql-parser";
await loadModule();
export class LabError extends Error {}
const allowed = new Set([
    "SelectStmt",
    "InsertStmt",
    "UpdateStmt",
    "DeleteStmt",
    "MergeStmt",
    "IndexStmt",
    "CreateStmt",
    "CreateTableAsStmt",
    "AlterTableStmt",
    "DropStmt",
    "TruncateStmt",
    "ViewStmt",
    "VacuumStmt",
    "TransactionStmt",
    "ExplainStmt",
    "CreateStatsStmt",
    "VariableShowStmt",
    "VariableSetStmt",
    "CreatePolicyStmt",
    "PrepareStmt",
    "ExecuteStmt",
    "DeallocateStmt",
    "RefreshMatViewStmt",
]);
const settings = new Set([
    "work_mem",
    "enable_seqscan",
    "enable_indexscan",
    "enable_bitmapscan",
    "enable_indexonlyscan",
    "enable_hashjoin",
    "enable_nestloop",
    "enable_mergejoin",
    "max_parallel_workers_per_gather",
    "plan_cache_mode",
    "transaction_isolation",
    "enable_partition_pruning",
]);
export function inspect(sql: string, script = false) {
    if (sql.length > 40000) throw new LabError("SQL exceeds 40,000 characters.");
    let parsed;
    try {
        parsed = parseSync(sql);
    } catch (error) {
        throw new LabError(error instanceof Error ? error.message : "Invalid SQL.");
    }
    const { stmts = [] } = parsed;
    if (!stmts.length || (!script && stmts.length !== 1))
        throw new LabError("Enter a single SQL statement or use Run all.");
    const bytes = Buffer.from(sql);
    return stmts.map((part) => {
        const node = part.stmt!;
        const kind = Object.keys(node)[0]!;
        if (!allowed.has(kind)) throw new LabError("Unsupported course statement " + kind);
        if ("VariableSetStmt" in node && !settings.has(node.VariableSetStmt.name ?? ""))
            throw new LabError("That setting is outside the lesson environment.");
        const target = "ExplainStmt" in node ? node.ExplainStmt.query : null;
        if (target && !/^(Select|Insert|Update|Delete|Merge|Execute)Stmt$/.test(Object.keys(target)[0]!))
            throw new LabError("EXPLAIN a query or prepared statement.");
        const start = part.stmt_location ?? 0;
        return {
            kind,
            sql: script
                ? bytes
                      .subarray(start, part.stmt_len ? start + part.stmt_len : undefined)
                      .toString()
                      .trim()
                : sql,
            statement: deparseSync(node),
            explained: target ? deparseSync(target) : null,
        };
    });
}
export type Statement = ReturnType<typeof inspect>[number];
