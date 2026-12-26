import { investigationProbes } from "./investigation-probes.ts";
import { programAnswers } from "./program-probes.ts";
import { changeAnswers } from "./change-probes.ts";
import { reportAnswers } from "./report-probes.ts";
import { writeFileSync } from "node:fs";
import { loadCourse } from "../server/course.ts";
import { readProgram } from "../server/programs.ts";
import type { Quest } from "../shared/contracts.ts";
import { rehearsals } from "../shared/rehearsals.ts";

function assessment(q: Quest): [string, string, string] {
    switch (q.mode) {
        case "result":
            reportAnswers(q);
            return [
                q.requiresPlan ? "server/grading.ts" : "server/database.ts",
                q.dataset +
                    " visible and hidden columns and row multiplicities" +
                    (q.ordered ? " in order" : "") +
                    (q.requiresPlan ? " plus matching plan capture and note length" : "") +
                    ". Reference, alternative and incorrect result (tests/report-probes.ts)",
                "Review transfer to fresh data",
            ];
        case "program":
            programAnswers(q);
            return [
                "content/programs/" + q.id + ".json5",
                readProgram("content", q.id)
                    .checks.map((c) => c.label)
                    .join(" | ") + ". Reference, alternative and incorrect program (tests/program-probes.ts)",
                "Review transfer to fresh data",
            ];
        case "change": {
            changeAnswers(q);
            const probes: Record<string, string> = {
                "stock-floor": "Repaired rows, validated constraint and accepted and rejected inserts",
                "bin-design": "Catalog shape, key, duplicate, null and nonpositive slot probes",
                "stock-import": "Exact inventory and staging after each of two imports",
            };
            return [
                "server/changes.ts",
                (probes[q.id] ??
                    "Stock and staging on two inventories" +
                        (/\bRETURNING\b/i.test(q.solution) ? " plus returned columns and rows" : "") +
                        (q.id === "replay-credit" ? " after first run and replay" : "")) +
                    ". Reference, alternative and incorrect change (tests/change-probes.ts)",
                "Review transfer to fresh data",
            ];
        }
        case "investigation":
            return [
                q.id === "two-counts" ? "server/grading.ts" : "server/observations.ts",
                investigationProbes(q).description +
                    (q.conclusion ? ", keyed conclusion" : "") +
                    " and note length. Reference, alternative and wrong outcome (tests/investigation-probes.ts)",
                "Review full experiment and explanation",
            ];
        case "decision":
            return ["server/app.ts", "Keyed choice and both distractors", "Review reasoning or test performance"];
        case "matching":
            return ["server/app.ts", "Exact assignment and rotated mismatch", "Test application on a new case"];
        case "lab":
            return [
                "lab-manager/manager.mjs",
                "17 to 18 schema, logged tables, keys, constraints, indexes, sequences, rows and checkout probe. Worked and atomic restores, unlogged table and silently dropped line on disposable copies (tests/migration.sh)",
                "Review independent cutover and rollback",
            ];
    }
}

// The first column of each pair is the brief. The second describes the
// automated boundary, which can be narrower than the project review sheet.
const projects = {
    bank: [
        "Serialize idempotent transfers and prevent overdrafts",
        "Contended replay, 23514, competing debits, exact postings and account reconciliation",
    ],
    tickets: [
        "Reserve seats under contention and expire holds",
        "Winner at initial and renewal races, expiry and second seat",
    ],
    analytics: ["Report cohorts and rolling sales", "Exact monthly and daily rows after duplicates and a calendar gap"],
    tenants: [
        "Isolate tenant data and audit writes",
        "Two logins, cross-tenant write denials, audit access and actor checks after schema change",
    ],
    events: [
        "Partition, deduplicate and expire events",
        "Exact ingested rows, partition identities, rollback and retained event",
    ],
    incident: [
        "Diagnose blocking and tune dispatch without losing data",
        "Blocker observed, unchanged rows and restored report at two scales. Plans printed only",
    ],
} as const;

const terminal = {
    packages: [
        "Install PostgreSQL client and server packages and recover an unpacked server",
        "Pinned Debian archives, corruption refusal, missing client dependency, two valid installation orders and running executable after restart on both releases (tests/packages.sh)",
    ],
    "source-build": [
        "Build PostgreSQL from a verified archive, stage it and validate the running server",
        "Checksum refusal, wrong release and block size, staged tools, 8 and 16 KiB blocks and durable fixture on both pins (tests/source-build.sh)",
    ],
    authentication: [
        "Configure ordered peer, SCRAM and certificate access and diagnose key rotation and provider failures",
        "Socket mapping, TLS identity, explicit denials, password expiry and stale credentials after rotation, PAM authentication, account denial and store loss, LDAP binds and outage, Ident refusal, RADIUS timeout and SCRAM controls (tests/authentication.sh), GSSAPI role mapping and KDC outage with a TGT, a service ticket and an empty cache (tests/gss.sh) on both releases, HTTPS OAuth grants, audience and scope denials, issuer and registry outages on 18.7 (tests/oauth.sh)",
    ],
    initialize: [
        "Initialize a cluster and load a template clone across a clean restart",
        "Locale, encoding, checksums, 22023, template marker, unchanged source, exact CSV and two clean stops on both releases (tests/initialize.sh)",
    ],
    psql: [
        "Script an atomic transfer and produce a machine-readable report with psql",
        "UPDATE help, quoted variables, error exit, rollback, committed balances and exact CSV or unaligned output on both releases (tests/psql.sh)",
    ],
    utilities: [
        "Choose safe client and server commands and diagnose rejected invocations",
        "Success and diagnostic checks for all 34 Part VI utilities beyond psql, two fixtures per release (tests/utilities.sh)",
    ],
    tables: [
        "Compare storage, visibility and recovery across six table designs",
        "Two sessions, clean restart, crash recovery, inherited and partitioned scans and socket-based foreign reads and writes on both releases (tests/tables.sh)",
    ],
    reference: [
        "Predict SQL results and errors and report the largest load per dock",
        "Exact results and SQLSTATEs for all 183 command IDs on both releases, changed data and alternative and rejected reports. Subscription definitions stay offline and a regression provider validates labels without enforcing access (tests/reference.sh)",
    ],
    portability: [
        "Port the latest shipment report to SQLite and classify keyword, syntax, behavior and limit differences",
        "Compare ordered rows before and after inserts on two fixtures with both PostgreSQL releases, four minimal probes, alternative and rejected queries and cleanup (tests/portability.sh)",
    ],
    indexes: [
        "Compare six index methods and design ordered, expression and partial covering indexes",
        "Executed plans, operator classes, scan comparisons, BRIN rechecks across two layouts, key order, expression and predicate matching, unique conflicts, INCLUDE, heap fetches, size and insert WAL with alternative and rejected designs on both releases (tests/indexes.sh)",
    ],
    search: [
        "Rank and highlight multilingual phrases and compare typo precision and storage with pg_trgm",
        "Parser tokens, dictionaries, stems, stop words, phrase distances, exact scores, highlights, labeled hits and precision before and after updates, both GIN paths and sizes, alternative and rejected designs on both releases (tests/search.sh)",
    ],
    json: [
        "Validate and edit shipment documents and compare JSON_TABLE and indexed JSONB queries with relational lines",
        "Duplicate keys, absent and null notes, rejected shapes, exact lines and patches, containment and path hits with two GIN classes, existence plans, alternative and rejected designs on both releases (tests/json.sh)",
    ],
    isolation: [
        "Trace snapshots and repair a lost update and write skew across two cash desks",
        "Statement barriers, four isolation levels, predicate locks, SQLSTATE 40001, whole-transaction retries, exact balances and alternative and rejected withdrawals on both releases (tests/isolation.sh)",
    ],
    capstone: [
        "Keep turnstiles writing through a lookup repair, migration, outage, recovery and rollback",
        "Two million taps, post-crash ledger reconciliation, grants, constraints, service budgets, rollback, changed workload and rejected deployments on both releases (tests/capstone.sh)",
    ],
    incidents: [
        "Triage, contain and recover Dispatch, communicate impact and test prevention on a blind repeat",
        "Twenty repairs, incomplete fixes and controls, masked loss, crash durability, replay, response files, prevention query and blind repeat assignment on both releases (tests/incidents.sh)",
    ],
    upstream: [
        "Report and repair a synthetic pg_config regression with a portable test and documentation patch",
        "Local Git patch replay, failing then passing TAP, German help, HTML references, color controls, boolean regression and deadlock isolation on both releases (tests/upstream.sh)",
    ],
    internals: [
        "Trace integer equality from bootstrap through selectivity and verify a dispatch backup",
        "Catalog OIDs, estimates, GDB return value and manifest checks against clean and damaged backups on both debug builds (tests/internals.sh)",
    ],
    callbacks: [
        "Trace parcel scans and replay an extension WAL record after an immediate stop",
        "Foreign, sampled, custom, heap and GiST scans against built-in controls plus checkpoint and redo LSN checks on both debug builds (tests/callbacks.sh)",
    ],
    modules: [
        "Trace server module failures, retries and shutdown during parcel dispatch",
        "Language errors, worker exit, slot recovery and archive retry on both releases plus synthetic OAuth rejection on 18 (tests/modules.sh)",
    ],
    pgxs: [
        "Upgrade a C parcel counter and preserve dependent data during removal",
        "PGXS regression on both releases covering casts, checked addition, aggregation, planner support, SPI error recovery, privileges, upgrade and removal (tests/pgxs.sh)",
    ],
    series: [
        "Recover missed meter rollups and verify a retired partition after reload",
        "pg_cron and shell outages, overlapping refreshes, late samples, hourly gaps, rotation, retention and restored UTF8, JSONB and search results on both releases (tests/series.sh)",
    ],
    fdw: [
        "Compare postgres_fdw joins and reconcile dispatch receipts after a partial commit",
        "Executed remote and local joins, SCRAM and permission failures, refused and lost connections, remote snapshots, rollback, deferred failures and replay after restart on both releases (tests/fdw.sh)",
    ],
    spatial: [
        "Validate a PostGIS delivery radius and budget pgvector nearest-neighbor search",
        "Coordinate transforms, distance units, mixed SRID rejection, executed GiST and HNSW scans, exact recall baseline and rejected recall, latency and storage decisions on both releases (tests/spatial.sh)",
    ],
    bundled: [
        "Install, exercise and remove the bundled modules and programs for a selected PostgreSQL release",
        "Appendices F and G on both pins, including permissions, failures, SPI triggers, disabled SELinux detection and cleanup (tests/bundled.sh)",
    ],
    managed: [
        "Decide whether to reopen checkout after a simulated Amazon RDS failover",
        "Restricted export, live transaction monitoring, receipt comparison, stale restore and authorized or withheld replay on both pins (tests/managed.sh)",
    ],
    patch: [
        "Patch a restored cluster and gate a major upgrade on a driver canary",
        "17.11 to 17.12 restart and 17.12 to 18.7 pg_upgrade, release checks, removed monitoring column, generated totals, plans, driver SQLSTATE and fallback after a denied reservation (tests/patch.sh)",
    ],
    cutover: [
        "Compare server moves under checkout traffic and recover acknowledged sales on the original writer",
        "Offline restore, same-major streaming on both pins, logical replication and pg_upgrade from 17 to 18, fenced routes, lag, extension and ICU versions, statistics, sequences and two rollback paths plus unsafe redirect rejection (tests/cutover.sh)",
    ],
    patroni: [
        "Route sales through Patroni after a leader crash or loss of one or two etcd voters",
        "Lease and writer checks, fencing, elapsed time, retry count, rejected and alternative SQL, streaming rejoin and reconciled receipts on both releases (tests/patroni.sh)",
    ],
    fence: [
        "Fence the isolated primary, rejoin it on the promoted timeline and reconcile acknowledged sales",
        "TCP partition, rejected and alternative promotion decisions, stopped writer, timeline history, pg_rewind, full reseed, read-only probe and ledger retries on both releases (tests/fence.sh)",
    ],
    cdc: [
        "Reconcile replayed credits and repair a filtered subscription after schema drift and conflicting writes",
        "Interrupted apply, durable offsets and origins, duplicate delivery, initial copy, partition routing, identity, column lists, sequence repair, alternative and rejected decisions on both releases (tests/cdc.sh)",
    ],
    slots: [
        "Forecast WAL disk pressure and reconcile receipts after losing a physical or logical slot",
        "Capped volumes, retained WAL, catalog age, measured allocation rates, checkpoint invalidation, standby reseed, decoded gaps, alternative and rejected alerts on both releases (tests/slots.sh)",
    ],
    quorum: [
        "Choose a fresh replica and reconcile synchronous and asynchronous receipts after promotion",
        "Priority and quorum waits, timed commits, cascading replay, snapshot cancellation, feedback bloat, exact surviving receipts, alternative and rejected routes on both releases (tests/quorum.sh)",
    ],
    integrity: [
        "Distinguish a damaged receipt index from a damaged heap and choose a repair",
        "Separate offline faults, pg_checksums, amcheck and pg_amcheck, rebuild or restore, exact sales, alternative and rejected decisions on both releases (tests/integrity.sh)",
    ],
    pitr: [
        "Recover five destructive changes while preserving later sales",
        "Separate WAL recovery targets, standby replay, dependent views, clerk reads, measured loss and elapsed time, alternative and rejected repairs on both releases (tests/pitr.sh)",
    ],
    incremental: [
        "Protect an incremental backup chain and recover the latest reachable receipts",
        "WAL summaries, two increments, manifest and WAL verification, restores after parent, file and WAL loss, alternative and rejected retention policies on both releases (tests/incremental.sh)",
    ],
    quota: [
        "Diagnose four full volumes and recover the service and its alerts",
        "Isolated table, temp, log and WAL faults, tablespace move, collector rotation, retention and bind redaction, restart, monitor outage, local inbox and alternative and rejected policies on both releases (tests/quota.sh)",
    ],
    maintenance: [
        "Recover a pinned vacuum horizon and compare maintenance operations",
        "Table thresholds, synthetic wraparound warnings, oldest snapshot, retained rows, XID and MultiXact ages, freeze progress, sampled lock spans and space across five operations with alternative and rejected policies on both releases (tests/maintenance.sh)",
    ],
    stream: [
        "Route a fresh manifest read and recover an interrupted COPY download",
        "Held snapshot and release, paused replay, LSN routing, ClientWrite waits, client memory, disconnect cleanup, full retry, alternative and rejected policies on both releases (tests/stream.sh)",
    ],
    outbox: [
        "Reconcile shipment credits after publisher and consumer crashes",
        "SIGKILL before and after delivery commits, competing leases, stale workers, duplicate deliveries, poison isolation, recovered jobs and credits, alternative and rejected receivers on both releases (tests/outbox.sh)",
    ],
    replay: [
        "Reconcile a lost commit reply and bound retries of an entire booking",
        "Dropped COMMIT response, idempotency keys, payload conflicts, constraint rollback, repeated 40001, jittered backoff, crash recovery, alternative and rejected claims on both releases (tests/replay.sh)",
    ],
    pooling: [
        "Keep tenant ticket lookups isolated across backend reuse",
        "Direct and PgBouncer session, transaction and statement routes, SQL and protocol statements, temporary tables, settings, locks, transaction boundaries, alternative and rejected lookups on both releases (tests/pooling.sh)",
    ],
    service: [
        "Bound HTTP query counts and recover dispatch capacity after a pool leak",
        "Node HTTP and worker traffic, migrations, bound exact values, transaction affinity, N+1 queries, queue and statement timeouts, administrative reserve, alternative and rejected views on both releases (tests/service.sh)",
    ],
    libpq: [
        "Trace a bound ticket lookup, recover from cancellation and pipeline failure and reclaim orphaned receipts",
        "SCRAM and query traces, text and binary binds, async cancellation, pipeline rollback, COPY, ECPG, large-object permissions and streaming, alternative and rejected cleanup views on both releases (tests/libpq.sh)",
    ],
    budget: [
        "Budget memory and connections and reject unsafe speedups during stock churn",
        "Repeated timings, spills, peak RSS, connections, heap and index space, live vacuum progress and alternative and rejected admission views on both releases (tests/budget.sh)",
    ],
    planner: [
        "Predict and reverse ticket plan changes under skew, memory limits and worker scarcity",
        "Executed plans, results and reversals for ten experiments with alternate and rejected reports on both releases (tests/planner.sh)",
    ],
    diagnose: [
        "Distinguish CPU, disk and lock delays and repair a ticket lookup regression",
        "Backend CPU ticks, disk bytes, wait samples, statement and I/O counters, logged plans and equal warm replays with alternative and rejected views on both releases (tests/diagnose.sh)",
    ],
    load: [
        "Find saturation across read, write and mixed workloads on two million skewed orders",
        "Repeated cold and warm pgbench sweeps, latency percentiles, errors, retries, counter totals and accepted and rejected views on both releases (tests/load.sh)",
    ],
    wal: [
        "Trace stock through buffer eviction, checkpoint images and crash recovery",
        "Dirty flags, shared reads and hits, WAL ranges, images in both tools, committed and pending rows after restart and accepted and rejected views on both releases (tests/wal.sh)",
    ],
    btree: [
        "Reconstruct ticket index splits and compare posting lists and fillfactor effects through churn",
        "Leaf links, free space, height, posting lists, heap TIDs, amcheck, exact logical rows and alternative and rejected views on both releases (tests/btree.sh)",
    ],
    heap: [
        "Follow parcel versions across snapshots, rollback, pruning and freezing",
        "Raw tuple headers, HOT redirects, indexed updates, retained versions, visibility bits, measured index-only heap fetches and accepted and rejected views on both releases (tests/heap.sh)",
    ],
    storage: [
        "Map a spool to physical files and measure receipt TOAST storage through update and vacuum",
        "Tablespace resolution, two main segments, FSM, VM, init, compression and chunk accounting, dead tuples, free bytes, alternative and rejected views on both releases (tests/storage.sh)",
    ],
    processes: [
        "Trace a dispatch query and match PostgreSQL processes to Linux PIDs",
        "Connection, analyzed tree, view rewrite, Gather, executed plan, worker waits, OS samples, vacuum and checkpoint logs, alternative and rejected rosters on both pins (tests/processes.sh)",
    ],
    languages: [
        "Calculate dispatch charges in PL/pgSQL, PL/Tcl, PL/Perl and PL/Python",
        "Stored bigint charges, NULL handling, error codes, creation and execution rights, file access and alternative and rejected functions on both isolated builds (tests/languages.sh)",
    ],
    triggers: [
        "Trace dispatch changes through rewrite rules, row and statement triggers and notifications",
        "Rewrite plans, trigger order and recursion, transition tables, deferred and DDL records, rollback, client delivery and reconnect on both pins",
    ],
    routines: [
        "Process a dispatch batch with a procedure and compare SQL functions and anonymous blocks",
        "Caller privileges, snapshot visibility, parallel plans, dynamic cursors, exception diagnostics, transaction boundaries and alternative and rejected routines on both releases (tests/routines.sh)",
    ],
    locks: [
        "Reconstruct a dispatch lock queue and deadlock and reconcile prepared transactions with a decision log",
        "Live blocker graphs, cancellation, table, row and advisory locks, savepoints, timeouts, victim retry, restart, late decisions, replay and alternative and rejected views on both releases (tests/locks.sh)",
    ],
    schema: [
        "Rebuild a manifest as owner and column reader and explain metadata visibility",
        "Two logins, exact information schema and catalog reports, reconstructed columns and constraints, local foreign key and rejected submissions on both releases (tests/schema.sh)",
    ],
    locale: [
        "Find labels that collide under a new collation, verify a unique index and resolve local timestamps",
        "Normalization, client bytes and errors, case folding, provider order and versions, failed and repaired migration, executed scan, changed collision reports, session zones, AT TIME ZONE types and daylight-saving round trips on both releases (tests/locale.sh)",
    ],
    functions: [
        "Calculate whole shares for valid batch labels and predict expression types and errors",
        "Exact values, pg_typeof and SQLSTATEs for sections 9.1–9.31, overloads, casts, polymorphism and common types, changed packing views and alternative and rejected submissions on both releases (tests/functions.sh)",
    ],
    types: [
        "Settle finite meter readings and predict type boundaries",
        "Exact results and SQLSTATEs for every Chapter 8 type family and transaction snapshots, plus changed settlement reports on both releases (tests/types.sh)",
    ],
    views: [
        "Edit a filtered queue and refresh a materialized view with an open reader",
        "Nested check options, base writes, stale and refreshed snapshots, lock conflict and reversible dependency cascades on both releases (tests/views.sh)",
    ],
    partitions: [
        "Rotate a range partition, route list and hash keys and verify partition pruning",
        "Table identity, archived and displaced rows, default and boundary routing, hash remainders and executed scans with pruning off and on across both releases (tests/partitions.sh)",
    ],
    orders: [
        "Design order snapshots, cap competing refunds, exclude overlapping prices and trace a cascading drop",
        "DDL, changed NULL and price rules, deferred checks, view dependencies and two-client price and refund races with commit and rollback on both releases (tests/orders.sh)",
    ],
    roles: [
        "Separate deployment, tenant and monitoring rights and audit bound values",
        "Membership options, effective grants, future objects, shadowing, owner bypass, tenant isolation and log canaries on both releases (tests/roles.sh)",
    ],
    settings: [
        "Trace setting precedence and restore a cluster after a rejected edit",
        "Included file, ALTER SYSTEM, command line, login and session sources, reload, pending restart and restored defaults on both releases (tests/settings.sh)",
    ],
    backfill: [
        "Backfill around a concurrent writer",
        "Only unlocked ID returned and both labels preserved after rollback",
    ],
    contention: ["Claim work and handle concurrent failures", "40P01, 40001, one claim and one clerk on duty"],
    operations: [
        "Enforce tenant isolation and promote a replica",
        "42501, snapshot, connection limit, replay catch-up and promoted total",
    ],
    rescue: ["Recover a deleted receipt selectively", "Restore totals and exact live rows after two repairs"],
    programs: [
        "Calculate fees, transfer cash and audit changes",
        "Boundary values, privileges, exceptions, rollback, balances and audit rows",
    ],
    move: [
        "Compare transfers and move a selected schema",
        "Serial and parallel reconciliation plus selective restore dependencies and permissions",
    ],
    transfer: [
        "Recover an interrupted restore and reverse cutover",
        "Permission and COPY failures, retry, conflict rollback and acknowledged writes",
    ],
    benchmark: [
        "Measure lookup and report performance before and after indexing",
        "Identical results and latency sample counts. No speed threshold",
    ],
    recovery: [
        "Reconcile receipts after crash and named-point recovery",
        "Exact survivor IDs after restart and promotion",
    ],
} as const;

const tours = {
    nodeLimit: ["Trace ExecLimit stopping requests", "ExecLimit calls and LIMIT_WINDOWEND with changed offsets"],
    nodeSeqscan: ["Trace ExecSeqScan to SeqNext", "SeqNext calls, scan rows and version-specific caller frames"],
    nodeSort: [
        "Trace blocking input in ExecSort",
        "ExecSort calls, input at tuplesort_performsort, top-N and index plans",
    ],
} as const;

export function inventory() {
    const rows = loadCourse().map((q) => {
        const [grader, check, gap] = assessment(q);
        return [
            q.id,
            q.mode,
            q.title + " — " + (q.prompts?.join(" | ") ?? q.task),
            q.mode === "lab" ? "tests/migration.ts" : "tests/smoke.ts",
            grader,
            check,
            "reference",
            gap,
        ];
    });
    for (const [id, r] of Object.entries(rehearsals))
        rows.push([
            id,
            "rehearsal",
            r.title + " — " + r.invariant,
            "tests/rehearsals.ts",
            "fieldwork/" + id + ".sh",
            "Script assertions, guided and changed fixtures, full and excerpted evidence, rejected wrong observation and wrong fixture, cleanup and download" +
                (id === "rollout"
                    ? ". Concurrent rollback, per-client parity and rejected unit error on both releases (tests/rollout.sh)"
                    : id === "backups"
                      ? ". Encrypted dump and WAL recovery, escrow, rotation, budget verdicts and rejected faults on both releases (tests/backups.sh)"
                      : ""),
            "scripted",
            "Review independent diagnosis",
        ]);
    for (const [id, [goal, check]] of Object.entries(projects))
        rows.push([
            id,
            "project",
            goal,
            "fieldwork/projects/submit.sh",
            "fieldwork/projects/assess.sh",
            check +
                ". First and retest with reference, alternative, rejected answer and clean repeat (tests/project-probes.ts)",
            "scripted",
            "Collect both submissions and review sheet",
        ]);
    for (const [id, [goal, check]] of Object.entries(terminal))
        rows.push([
            id,
            "terminal",
            goal,
            id === "portability"
                ? "fieldwork/portability.py"
                : id === "source-build"
                  ? "fieldwork/build-source.sh"
                  : ["benchmark", "recovery"].includes(id)
                    ? "compose.yaml"
                    : "fieldwork/run.sh",
            "fieldwork/" + (id === "programs" ? "programs/check" : id) + ".sh",
            check,
            "scripted",
            "Assess independent execution",
        ]);
    for (const [id, [goal, check]] of Object.entries(tours))
        rows.push([
            id,
            "source",
            goal,
            "fieldwork/run.sh",
            "fieldwork/executor.sh",
            check + " on both debug builds, alternative and rejected predictions (tests/executor.sh)",
            "scripted",
            "Review independent prediction, trace and explanation",
        ]);
    return rows;
}

export function render() {
    return (
        [
            ["id", "kind", "objective", "runner", "check_source", "strongest_check", "evidence", "next_review"],
            ...inventory(),
        ]
            .map((row) => row.map((value) => value.replace(/\s+/g, " ").trim()).join("\t"))
            .join("\n") + "\n"
    );
}

if (import.meta.main) writeFileSync("audit/course.tsv", render());
