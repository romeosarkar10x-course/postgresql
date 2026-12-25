import type { Plan } from "../shared/contracts.ts";
import type { Casebook } from "./state.ts";

type Run = Awaited<ReturnType<Casebook["evidence"]>>[number];
type Node = Plan["Plan"];
function nodes(node?: Node): Node[] {
    return node ? [node, ...(node.Plans ?? []).flatMap(nodes)] : [];
}
function actual(run: Run) {
    const plan = run.plan?.Plan;
    if (plan) return plan["Actual Rows"];
    // The planner desk uses Run with EXPLAIN EXECUTE, which prints fractional rows on PostgreSQL 18.
    const line = String(run.rows[0]?.[0]);
    const match = /\(actual .*?rows=(\d+(?:\.\d+)?) loops=\d+\)/.exec(line);
    return match ? Number(match[1]) : undefined;
}
function lsn(value: unknown) {
    const parts = /^([\da-f]{1,8})\/([\da-f]{1,8})$/i.exec(String(value));
    return parts ? BigInt("0x" + parts[1] + parts[2]!.padStart(8, "0")) : -1n;
}
function scalar(run: Run) {
    const value = run.rows[0]?.[0];
    return run.rows.length === 1 && /^\d+$/.test(String(value)) ? Number(value) : NaN;
}
function reads(run: Run, table: string) {
    return nodes(run.plan?.Plan).some((n) => n["Relation Name"] === table && Number(n["Actual Loops"]) > 0);
}

// Use the same ordered observations as the SQL/session/SQLSTATE checks.
// No time thresholds, fixed scan choices or assumptions about statistics refresh.
export function observation(id: string, runs: Run[], steps: Run[]) {
    const matching = (pattern: RegExp) => runs.filter((r) => !r.error && pattern.test(r.statement));
    const latest = (pattern: RegExp) => matching(pattern).at(-1);
    const at = (index: number) => steps[index]!;
    const pair = (a: number, b: number) =>
        reads(at(a), "orders") &&
        reads(at(b), "orders") &&
        Number(actual(at(a))) > 0 &&
        actual(at(a)) === actual(at(b));
    switch (id) {
        case "ledger-inventory": {
            const inventory = latest(/pg_total_relation_size/i);
            const [count, estimate, heap, total] = inventory?.rows[0] ?? [];
            return inventory?.rows.length === 1 &&
                Number(count) > 0 &&
                estimate != null &&
                Number(estimate) >= 0 &&
                Number(heap) > 0 &&
                Number(total) > Number(heap) &&
                /n_live_tup/i.test(inventory.statement)
                ? null
                : "Return one orders row with the exact count, live estimate, heap bytes and total bytes in that order.";
        }
        case "plan-trail":
            return [0, 1].every((i) => reads(at(i), "orders") && reads(at(i), "payments")) &&
                Number(actual(at(0))) > 0 &&
                Number(actual(at(1))) > Number(actual(at(0)))
                ? null
                : "Use Plan on both joins and check that removing the merchant filter returns more groups.";
        case "gate-index": {
            const size = latest(/pg_relation_size/i);
            const name = /^create index (\w+) on/i.exec(at(1).statement)?.[1];
            return pair(0, 2) &&
                actual(at(0)) === 5 &&
                /where.*status.*paid/is.test(at(1).statement) &&
                name &&
                size &&
                size.statement.includes("'" + name + "'") &&
                scalar(size) > 0
                ? null
                : "Use Plan to retrieve five rows before and after creating the paid partial index. Measure its positive size in bytes.";
        }
        case "fair-skew": {
            const stats = latest(/pg_stats/i);
            return reads(at(0), "orders") &&
                reads(at(1), "orders") &&
                Number(actual(at(0))) > Number(actual(at(1))) &&
                Number(actual(at(1))) > 0 &&
                stats?.rows.length === 1 &&
                stats.rows[0]?.some((v) => v != null) &&
                /merchant_id/i.test(stats.statement)
                ? null
                : "Use Plan for a busy and a quieter represented merchant, then return the merchant_id statistics row.";
        }
        case "blocked-clerk":
            return scalar(at(1)) === 1 && scalar(at(4)) === 1
                ? null
                : "Return the first order ID from both the original lock and the successful retry.";
        case "query-path":
            return pair(1, 2)
                ? null
                : "Use Plan and check that both paths read orders and return the same nonzero row count.";
        case "heap-visit":
            return pair(1, 3) && at(2).affectedRows === 1
                ? null
                : "Use Plan on the same nonempty lookup before and after updating one row.";
        case "sort-spill": {
            const sort = (i: number) => nodes(at(i).plan?.Plan).find((n) => n["Sort Method"]);
            const low = sort(1),
                high = sort(3);
            return low?.["Sort Space Type"] === "Disk" &&
                high?.["Sort Space Type"] === "Memory" &&
                Number(low["Temp Written Blocks"]) > 0 &&
                low["Actual Rows"] === 24000 &&
                high["Actual Rows"] === 24000
                ? null
                : "Use Plan to sort all 24,000 rows. Check for a disk spill at 64kB and an in-memory sort at 16MB.";
        }
        case "ledger-growth": {
            const hot = latest(/^update hot_copy/i)?.affectedRows;
            const stats = latest(/n_tup_hot_upd/i);
            return hot &&
                hot === latest(/^update indexed_copy/i)?.affectedRows &&
                ["hot_copy", "indexed_copy"].every((name) =>
                    stats?.rows.some(
                        ([table, updates, hotUpdates, bytes]) =>
                            table === name &&
                            updates != null &&
                            hotUpdates != null &&
                            Number(updates) >= Number(hotUpdates) &&
                            Number(bytes) > 0,
                    ),
                )
                ? null
                : "Update equal nonzero batches. Return each copy's name, update count, HOT count and heap bytes.";
        }
        case "last-commit": {
            const [before, during, after] = [0, 2, 4].map((i) => at(i).rows[0] ?? []);
            return [before, during, after].every((r) => Number(r?.[0]) === 1 && r?.[1] != null) &&
                before![1] !== during![1] &&
                before![1] === after![1] &&
                lsn(before![2]) >= 0n &&
                lsn(during![2]) > lsn(before![2]) &&
                lsn(after![2]) >= lsn(during![2])
                ? null
                : "Show order 1's ID, total and WAL position before the change, after it and after rollback. Check WAL advance and total restoration.";
        }
        case "event-archives": {
            const scanned = (pattern: RegExp) =>
                new Set(
                    nodes(latest(pattern)?.plan?.Plan)
                        .filter((n) => n["Relation Name"] && Number(n["Actual Loops"]) > 0)
                        .map((n) => n["Relation Name"]),
                );
            const range = scanned(/explain.*cargo_events.*occurred\s*>=/is),
                wrapped = scanned(/explain.*to_char/is);
            return range.size === 1 && wrapped.size > 1 && [...range].every((name) => wrapped.has(name))
                ? null
                : "Use Plan and compare one scanned partition for February with multiple scanned partitions for to_char.";
        }
        case "planner-desk": {
            const [busy, quiet, reusedBusy, reusedQuiet] = [2, 3, 5, 6].map((i) => actual(at(i)));
            return Number(busy) > Number(quiet) && Number(quiet) > 0 && busy === reusedBusy && quiet === reusedQuiet
                ? null
                : "Run EXPLAIN ANALYZE on both values under each plan mode. Check that actual counts differ by merchant and agree across modes.";
        }
        case "cargo-ingest": {
            const writes = matching(/^insert into cargo_state/i).slice(-4);
            const result = latest(/from cargo_state/i);
            return [1, 0, 1, 0].every((n, i) => writes[i]?.affectedRows === n) &&
                result?.rows.length === 1 &&
                result.rows[0]?.join(",") === "1,2,21"
                ? null
                : "Check the four write counts (insert, replay, newer, stale) and return ID, revision and units for the newest cargo.";
        }
        case "night-watch": {
            const skew = runs
                .slice(runs.indexOf(at(7)) + 1, runs.indexOf(at(8)))
                .find((r) => /from watch/i.test(r.statement));
            const final = latest(/from watch/i);
            return [2, 3, 10, 11].every((i) => scalar(at(i)) === 2) &&
                skew &&
                scalar(skew) === 0 &&
                final &&
                runs.indexOf(final) > runs.indexOf(at(15)) &&
                scalar(final) === 1
                ? null
                : "Count on-duty keepers in both sessions before each pair of writes and again after each pair of commits.";
        }
        case "merchant-window": {
            const visible = latest(/from tenant_ledger/i);
            const policies = latest(/pg_policies/i);
            return visible?.rows.length === 1 &&
                scalar(visible) === 1 &&
                /merchant_id/i.test(visible.statement) &&
                policies?.rows.some(
                    (row) =>
                        row.includes("tenant_ledger") &&
                        row.includes("SELECT") &&
                        row.some((v) => /merchant_id\s*=\s*1\b/i.test(String(v))),
                )
                ? null
                : "Return distinct visible merchant IDs and inspect the tenant_ledger SELECT policy including its predicate.";
        }
        case "recovery-watch": {
            // A separate blocker lookup can appear between the two state readings.
            const activity = (start: number, end?: number) =>
                runs
                    .slice(runs.indexOf(at(start)) + 1, end === undefined ? undefined : runs.indexOf(at(end)))
                    .filter((r) => r.session === "B" && /pg_stat_activity/i.test(r.statement))
                    .flatMap((r) => r.rows.filter((row) => row.includes("Ledger A")));
            const after = activity(3);
            return activity(1, 3).some((row) => row.includes("idle in transaction")) &&
                after.some((row) => row.includes("idle")) &&
                !after.some((row) => row.includes("idle in transaction"))
                ? null
                : "Include application_name and state for Ledger A while its transaction is open and after commit.";
        }
        default:
            return "No observation check is configured.";
    }
}
