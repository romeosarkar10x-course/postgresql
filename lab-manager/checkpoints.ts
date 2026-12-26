import type { Rehearsal } from "../shared/rehearsals.ts";

// A zero exit is required by runAttempt. Also bind observations to the
// fixture, client and final state. Parallel restores may finish in either order.
const checkpoints: Record<Rehearsal, (n: number) => (string | RegExp)[]> = {
    backups: (n) =>
        ["logical", "physical"].map((kind, i) => {
            const rows = n + i;
            return new RegExp(
                `^${kind} clerk_rows=${rows} total_cents=${(rows * (rows + 1)) / 2} constraints=passed digest=passed next_id=[0-9]+ lost_orders=${2 - i} loss_window_ms=`,
            );
        }),
    corruption: (n) => [
        /global\/pg_control.*Permission denied/,
        /recovery ended before configured recovery target was reached/,
        /recovery stopping before commit of transaction [0-9]+/,
        /^\s*2\s*\|\s*20\s*\|\s*123\s*$/,
        `Verified all ${n + 1} receipts including later valid writes.`,
    ],
    rollout: (n) => [
        /^Interrupted batch rolled back\./,
        "Invalid unique index detected. Rebuilding for lookup only.",
        "v1 read 444 g after commit. Redeploying v2.",
        ...[5432, 5433].map((port) => `v1 and v2 verified ${n + 2} parcel weights on port ${port}.`),
        `Verified ${n + 3} parcels on both servers.`,
    ],
    connections: (n) => [
        /^Fresh administrator canceled backend .*\(57014\)$/,
        /^Attempt 3 SQLSTATE 55P03 after /,
        "Retry limit reached with no partial charges. Releasing blocker for a new request.",
        new RegExp(`^Backend [0-9]+ recovered[.] Orders 1 and ${n} charged exactly once each[.]$`),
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
        ].map((key) => new RegExp(`^${key} ([0-9]+ ){4}.+`)),
        /^backup_age_ms .* Replaced stale dump and verified restored receipts$/,
    ],
    availability: (n) => [
        /password authentication failed/,
        /certificate verify failed/,
        "Old data directory quarantined and endpoint down. Promoting 5433.",
        `Confirmed request ${n + 1} survived promotion before retry`,
        "Reconnected and retried on 5433",
        ...[5433, 5432].map(
            (p) => `Port ${p} verified ${n + 2} charges, zero missing, extra, duplicate or incorrect effects`,
        ),
    ],
    upgrade: (n) => [
        ...[17, 18].map((major) => `PostgreSQL ${major}, ${n} items, highest five SKUs for shop 1`),
        "Both versions returned these rows and reserved one unit before rollback (10 → 9 → 10).",
        "Promotion blocked. Reads match but reservation failed with SQLSTATE 42501.",
        "Fallback verified. A fresh connection saw 9 units on PostgreSQL 17. PostgreSQL 18 still matches the backup.",
    ],
    physical: (n) => [
        /Zero bytes outstanding through /,
        "Source stopped and checkout disconnected.",
        `Reconnected to destination. Request ${n + 1} present before retry. Retry inserted zero rows.`,
        `Verified ${n + 2} unique payments with no missing, extra or incorrect effects.`,
    ],
    logical: (n) => [
        "Update rejected without replica identity. Primary key installed.",
        `PostgreSQL 17 refused new sessions. In-flight sale ${n + 2} committed and writer disconnected.`,
        `Final commit visible and all ${n + 1} rows match.`,
        `Sequence advanced from unused to ${n + 3}. PostgreSQL 18 accepted payment ${n + 4}. Source remains fenced.`,
    ],
    compare: (n) => [
        ...["restored on PostgreSQL 17", "logical on PostgreSQL 18", "upgraded on PostgreSQL 18"].map(
            (stage) => new RegExp(`^${stage}, ${n} rows, hstore [0-9.]+$`),
        ),
        "Rollback verified on 17. Original rows intact, fresh session sees 9 units.",
    ],
};
export function verified({ template, rows, output }: { template: Rehearsal; rows: number; output: string }) {
    const lines = output.split("\n");
    return checkpoints[template](rows).every((check) =>
        typeof check === "string" ? lines.includes(check) : lines.some((line) => check.test(line)),
    );
}
