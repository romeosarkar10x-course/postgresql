import type { Quest } from "../shared/contracts.ts";
import assert from "node:assert/strict";

// Change one measurement in the walkthrough without removing its SQL checkpoint.
export const probes: Record<string, [string, number, string, string, string]> = {
    "ledger-inventory": [
        "heap and total bytes with row counts",
        1,
        "relname = 'orders'",
        "relname IN ('orders')",
        "relname = 'missing'",
    ],
    "plan-trail": [
        "larger actual join output without filter",
        1,
        "GROUP BY o.id",
        "GROUP BY 1",
        "GROUP BY o.id LIMIT 1",
    ],
    "gate-index": [
        "five rows before and after paid index and positive index bytes",
        2,
        "LIMIT 5",
        "FETCH FIRST 5 ROWS ONLY",
        "LIMIT 4",
    ],
    "fair-skew": [
        "busy versus quiet actual rows and statistics sample",
        2,
        "merchant_id = 2",
        "merchant_id = 2 AND total IS NOT NULL",
        "merchant_id = 2 AND total < 0",
    ],
    "blocked-clerk": [
        "order 1 locked and retried after 55P03",
        6,
        "ORDER BY id",
        "ORDER BY id ASC",
        "ORDER BY id DESC",
    ],
    "two-counts": [
        "six ordered counts matched to report",
        5,
        "count(*)",
        "count(id)",
        "count(customer_id) FILTER (WHERE false)",
    ],
    "query-path": [
        "orders read with equal nonzero actual rows",
        2,
        "status = 'paid'",
        "status IN ('paid')",
        "status = 'pending'",
    ],
    "heap-visit": ["consistent actual rows around one update", 3, "id = 1", "id IN (1)", "id = -1"],
    "sort-spill": ["disk then memory sort of 24000 rows and temp writes", 1, "= '64kB'", "TO 64", "= '64MB'"],
    "ledger-growth": [
        "equal nonempty updates and both heap and counter rows",
        4,
        "id % 10 = 0",
        "mod(id,10) = 0",
        "id % 10 = 11",
    ],
    "last-commit": ["WAL advance and restored order total", 3, "total + 1", "total + 2", "total + 0"],
    "event-archives": [
        "one versus multiple scanned partitions",
        5,
        "= '2025-02'",
        "IN ('2025-02')",
        "= '2025-02' AND occurred >= DATE '2025-02-01'",
    ],
    "planner-desk": [
        "actual counts differ by merchant and agree across plan modes",
        0,
        "SELECT id",
        "SELECT id, total",
        "SELECT count(*)",
    ],
    "cargo-ingest": [
        "four affected-row counts and final revision and quantity",
        4,
        "excluded.revision > cargo_state.revision",
        "cargo_state.revision < excluded.revision",
        "excluded.revision < cargo_state.revision",
    ],
    "night-watch": [
        "keeper counts before and after both rounds and 40001",
        10,
        "count(*)",
        "count(id)",
        "count(*) + 2",
    ],
    "merchant-window": [
        "visible merchant and policy sample",
        3,
        "merchant_id = 1",
        "(merchant_id = 1) AND true",
        "merchant_id = 2",
    ],
    "recovery-watch": [
        "Ledger A idle in transaction then idle",
        5,
        "usename = current_user",
        "usename IN (current_user)",
        "usename = current_user AND application_name = 'Ledger B'",
    ],
};

export function investigationProbes(q: Quest) {
    const probe = probes[q.id];
    assert(probe, q.id);
    const [description, index, source, alternative, mistake] = probe;
    const edit = (replacement: string) =>
        q.walkthrough.map((step, i) => {
            if (index !== i) return step;
            assert(step.sql.includes(source), q.id);
            return { ...step, sql: step.sql.replace(source, replacement) };
        });
    return { description, alternative: edit(alternative), mistake: edit(mistake) };
}
