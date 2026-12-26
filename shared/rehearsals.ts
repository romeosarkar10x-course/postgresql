// Shared by the browser, app and the standalone manager. No Docker or shell options cross the API.
export const rehearsals = {
    backups: {
        title: "Backup and restore",
        prediction: "How many orders will each clerk see, and can you infer the recovery time from those counts?",
        scenario: "The source disappears after one unarchived order.",
        invariant:
            "Both restores enforce clerk access, keys and constraints. The WAL restore recovers one more order than the dump.",
        guide: "Compare lost_orders and loss_window_ms for each clean host. Check the 5 s loss and 30 s recovery budgets separately.",
        rows: 100,
    },
    corruption: {
        title: "Accidental deletion and corruption",
        prediction: "Which recovered values should replace live receipts after later sales?",
        scenario: "A bad transaction damages three receipts. A copy is unreadable and a WAL segment is missing.",
        invariant: "Recovery stops at the gap. Repair restores only damaged values and preserves later sales.",
        guide: "Find the last reachable restore point. After replacing the segment, compare the recovered and live values for ID 2.",
        rows: 6,
    },
    rollout: {
        title: "Application migration",
        prediction: "What will the old client read after the new client commits during rollback?",
        scenario: "Old and new parcel clients write different units during a blocked schema change.",
        invariant: "An interrupted batch rolls back. Grams and kilograms agree on both servers before retirement.",
        guide: "Find the lock timeout, skipped row and invalid index. Compare statement latency and standby lag across phases.",
        rows: 25,
    },
    connections: {
        title: "Connections and overload",
        prediction: "Which errors merit another attempt, and how many charges should survive?",
        scenario: "All ordinary slots are busy and a reused backend carries tenant state.",
        invariant: "An administrator can still cancel work. Retries are bounded and each charge lands once.",
        guide: "Check the pool division, compare session and transaction scope, then trace cancellation and timeout codes.",
        rows: 25,
    },
    monitoring: {
        title: "Monitoring and incident response",
        prediction: "Which signals should fall after replay resumes and the old backup is replaced?",
        scenario: "Seven incidents affect latency, locks, disk, WAL, vacuum, replication and backup age.",
        invariant:
            "Every signal crosses its threshold and clears after intervention. A fresh dump restores successfully.",
        guide: "Read the final report by signal. Compare each baseline, peak and cleared value, then identify the slowest recovery.",
        rows: 3000,
    },
    availability: {
        title: "Security and availability",
        prediction: "If checkout retries after promotion, how many charges should appear on each server?",
        scenario: "Credentials and certificates rotate. A committed charge loses its reply before failover.",
        invariant: "Stale credentials fail. After fencing and promotion, both servers show one effect per request.",
        guide: "Trace both trust failures, the lost reply, promotion and reconnect. Check both ports after the standby rebuild.",
        rows: 32,
    },
    upgrade: {
        title: "Major upgrade and fallback",
        prediction: "Which canary should decide promotion, and where can a fresh reservation succeed?",
        scenario: "An upgraded PostgreSQL 18 candidate can read stock but loses write access.",
        invariant: "Block promotion on the failed reservation and prove fallback on a restored PostgreSQL 17 copy.",
        guide: "Compare plans and transaction probes. Find SQLSTATE 42501 and explain why a read-only canary would miss it.",
        rows: 5000,
    },
    physical: {
        title: "Physical server move",
        prediction: "When can checkout reconnect safely, and how many rows should the retry insert?",
        scenario: "A PostgreSQL 17 standby falls behind while the last payment reply is lost.",
        invariant:
            "Replay catches up before fencing. Checkout reconnects to the promoted standby without duplicating the payment.",
        guide: "Compare the drain and replay positions. Find the disconnection and verify how many rows the retry inserted.",
        rows: 5000,
    },
    logical: {
        title: "Logical server move",
        prediction: "What ID should the first new payment receive relative to the last committed sale?",
        scenario: "Writes continue during a 17 to 18 move, including a cancelled payment that consumes an ID.",
        invariant:
            "The final commit and all rows match. New IDs skip the cancelled payment and the old writer stays fenced.",
        guide: "Trace replica identity, schema changes and the in-flight sale. Compare the final committed ID with the sequence value.",
        rows: 5000,
    },
    compare: {
        title: "Compare pg_upgrade and logical restore",
        prediction: "What should a fresh session on 17 see after separate writes on both candidates and rollback?",
        scenario: "Two PostgreSQL 18 candidates must preserve a restored PostgreSQL 17 stock ledger.",
        invariant: "Both methods preserve hstore data and application reads after ANALYZE. Rollback on 17 still works.",
        guide: "Compare the three plans and extension versions. Check the original stock after writes to each candidate.",
        rows: 5000,
    },
} as const;

export type Rehearsal = keyof typeof rehearsals;
export function isRehearsal(value: unknown): value is Rehearsal {
    return typeof value === "string" && Object.hasOwn(rehearsals, value);
}
