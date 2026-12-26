# The Night Market Ledger · A PostgreSQL campaign

At dusk, the ferry arrives with the first merchants for the lantern fair. Isha, the market treasurer, puts a ledger on
your desk. “A hundred paid orders. A hundred and twenty-seven lines on my payout sheet. Which number do I sign?” She
gives you the brass key to the records office. This is your first shift as its keeper.

## Play locally

Start in the directory containing `compose.yaml` with Docker Engine and Docker Compose available. The stack uses Linux
amd64 PostgreSQL 17.12 images and a Docker local volume backed by tmpfs.

```sh
docker compose up -d --build
```

Open **http://127.0.0.1:8000** and choose _Whose receipt is it?_ Pick a lead, run its query, and inspect the rows. The
objective gives the exact output columns. Use **Explain** to execute a SELECT and inspect its actual plan. Use
**Submit** for feedback. In an investigation, run each experiment, record your observations and answer the question in
**Notes**, then submit your concluding query. Keep the walkthrough’s result columns in order and use **Explain** for
plan comparisons. The grader checks selected results, plans and write counts. Compare your explanation with the worked
review. Resetting the fixture keeps your history but starts a new set of observations for that investigation.

- **Navigation.** The quest log lists 530 exercises across 12 skills. Filter by assessment, skill, difficulty or
  progress, or search by title, ID or task. Start with the campaign, open Internals alongside module 5, or jump to a
  studio. The casebook keeps drafts, notes, completion and run history. You can export a copy from the browser.
- **Lab controls.** SQL workbench quests have their own tables and two independent database sessions. Use **Run
  statement** (Ctrl or Command + Enter) for the statement under the cursor or your selection. **Run all** executes the
  tab in order. Earlier commits can survive a later failure. Run guided steps individually. Workshop accepts a script.
  Reports accept one statement. Decisions use a choice and optional notes. Use **Lab settings** to restore the small
  fixture or add 60,000 rows for the selected dataset. Reset closes both sessions and replaces that quest’s tables. The
  casebook uses a separate volume by default. You can [store progress in Turso](#store-course-progress-in-turso).
- **Local operation.** The first launch downloads the images and Node.js dependencies. The learner interface and
  database then run locally. Use `docker compose logs app` for diagnostics and `docker compose down` to stop while
  preserving data. To use another port, set `LEDGER_PORT=8080` before the launch command and open port 8080.
- **Order design.** [Submit a schema and refund function](fieldwork/orders.md) and race two clerks posting refunds and
  historical prices on both releases.
- **Table kinds.** [Compare six table designs](fieldwork/tables.md) across sessions, clean shutdown and crash recovery.
- **Partitioning.** [Rotate a batch](fieldwork/partitions.md), check range, list and hash routing and compare scans with
  partition pruning off and on.
- **Views.** [Edit a dispatch queue](fieldwork/views.md), refresh a materialized view with an open reader and trace
  dependencies through a reversible drop.
- **SQL reference.** [Report the largest load per dock](fieldwork/reference.md) and predict query results, returned
  rows, stored changes and SQLSTATEs on both releases.
- **Type boundaries.** [Settle finite meter readings](fieldwork/types.md) and predict how both releases handle numeric
  limits, text and binary widths, Boolean input, time changes, addresses, geometry, XML and UUIDs.
- **Function boundaries.** [Calculate whole shares per crate](fieldwork/functions.md) and predict values, result types
  and errors across sections 9.1–9.31, overloaded calls, casts, polymorphic arrays, UNION and CASE.
- **Text and time zones.** [Find labels that collide](fieldwork/locale.md) under ICU, trace client bytes and verify a
  unique index after a collation change. Resolve repeated and skipped local times across daylight-saving changes.
- **Schema reconstruction.** [Rebuild a shipping manifest](fieldwork/schema.md) as the owner and a column reader.
  Explain why their reports differ and verify the new foreign key.
- **SQL portability.** [Port a dispatch report to SQLite](fieldwork/portability.md) and compare results with both
  PostgreSQL releases before and after new shipments arrive. Requires Python 3.11+ with SQLite 3.31+.
- **Index methods.** [Choose indexes for the dispatch desk](fieldwork/indexes.md) and compare actual plans, exact
  matches, storage and insert WAL on ordered and shuffled heaps. Test partial uniqueness and track heap fetches after an
  update.
- **Multilingual search.** [Find a dispatch notice](fieldwork/search.md) in English or Spanish. Rank and highlight
  phrases, then compare typo precision and index sizes with pg_trgm.
- **JSON storage.** [Correct a shipment](fieldwork/json.md) and compare JSON_TABLE with relational line items. Check
  missing and null notes, validate incoming arrays and compare two GIN strategies for the same queries.
- **Transaction isolation.** [Run two cash desks](fieldwork/isolation.md) and trace a lost debit and write skew. Verify
  predicate locks and committed balances after a serialization failure and retry.
- **Lock queues.** [Trace blocked dispatch jobs](fieldwork/locks.md), cancel a waiting request, recover from a deadlock
  and use a decision log to resolve prepared transactions after restart.
- **Server routines.** [Close a dispatch batch](fieldwork/routines.md) with a cursor, inspect rejection receipts and
  compare function snapshots, parallel plans and caller privileges.
- **Dispatch alerts.** [Trace an insert and a bulk update](fieldwork/triggers.md) through rewrite rules and triggers.
  Reconcile audit records with notifications across rollback, commit and reconnect.
- **Procedural languages.** [Calculate a dispatch charge](fieldwork/languages.md) in PL/pgSQL, PL/Tcl, PL/Perl and
  PL/Python. Compare type conversion, error codes and who can create or execute each function.
- **Relation files and TOAST.** [Trace a receipt](fieldwork/storage.md) from heap to overflow chunks, reconcile segments
  and forks with physical files and measure space available for reuse after vacuum.
- **Heap versions.** [Follow a parcel](fieldwork/heap.md) through two snapshots and a rollback. Decode HOT links and
  compare visibility bits with index-only heap fetches before and after vacuum.
- **B-tree pages.** [Trace ticket index splits](fieldwork/btree.md) at two fillfactors and unpack duplicate queue keys
  into heap locations before and after churn.
- **Load testing.** [Sweep 5 to 200 clients](fieldwork/load.md) against two million orders. Compute latency percentiles
  and find where throughput levels off for reads, writes and mixed transactions.
- **Performance diagnosis.** [Distinguish CPU, disk and lock delays](fieldwork/diagnose.md) and verify a ticket lookup
  repair with the same requests, results and cache conditions.
- **Plan selection.** [Compare ticket plans](fieldwork/planner.md) through ten reversible changes. Predict join choices,
  spills and worker launches and check the results on both releases.
- **Backup and restore.** [Recover the order server](fieldwork/operations.md#losing-the-order-server) from encrypted
  dumps and archived WAL. Compare data loss and recovery times on both releases.
- **Production capstone.** [Operate a turnstile service](fieldwork/capstone.md) under traffic through a release, write
  outage and rollback. [Grade the recovered receipts and repeat](fieldwork/capstone.md#read-the-grade) under a changed
  workload. See [manual coverage and gaps by major](manual/LEDGER.md#coverage-and-gaps-by-major) separately.
- **Incident Room.** [Take a Dispatch shift](fieldwork/incidents.md) and investigate a blind page on either release.
- **Upstream review.** [Repair a synthetic pg_config regression](fieldwork/upstream.md) and review a portable test,
  documentation patch and rendered links on both releases.
- **Backend internals.** [Trace integer equality](fieldwork/internals.md) from catalog initialization to a GDB
  breakpoint and compare a decoded backup manifest with pg_verifybackup.
- **Scan callbacks.** [Trace a parcel](fieldwork/callbacks.md) through five scan interfaces and match a custom WAL
  record to its recovery log entry.
- **Server modules.** [Trace a dispatch](fieldwork/modules.md) through worker failure, decoding and archive retries,
  shutdown and synthetic OAuth rejection on 18.
- **C extensions.** [Upgrade the parcel counter](fieldwork/pgxs.md). Compare plans, recover from SPI errors and preserve
  the manifest through removal.
- **Time series.** [Recover the meter report](fieldwork/series.md). Compare pg_cron and external refreshes after an
  outage, correct late readings and verify archived data after reload.
- **Foreign tables.** [Trace a dispatch across two depots](fieldwork/fdw.md). Compare pushed and local joins, diagnose
  connection failures and reconcile receipts after a partial commit.
- **PostGIS and pgvector.** [Check the delivery radius and product suggestions](fieldwork/spatial.md). Validate
  coordinate systems and executed scans, then compare recall, latency and index size with your targets.
- **Bundled modules and programs.** [Audit the installed tools](fieldwork/bundled.md) on both releases. Test privileges,
  trigger behavior, archive retry and removal, then classify third-party packages by server version.
- **Managed recovery.** [Respond to a simulated RDS failover](fieldwork/managed.md). Compare checkout receipts with a
  live export and decide when to reconnect, replay or escalate.
- **Upgrade rehearsal.** [Patch a restored copy and upgrade to 18](fieldwork/patch.md). Compare plans, generated totals
  and driver errors, then reject a failed write and return to the backup.
- **Live server moves.** [Compare four cutover methods](fieldwork/cutover.md) under checkout traffic. Measure lag and
  pauses, then bring the original writer back with all new sales.
- **Patroni.** [Lose a leader or etcd voters](fieldwork/patroni.md), time the next sale and check the writer lease,
  fencing and rejoin against manual promotion.
- **Fencing.** [Cut the replication link](fieldwork/fence.md), prove the old writer is stopped, compare timelines and
  reconcile sales after rewind or a full reseed.
- **Change data capture.** [Replay credits after interruption](fieldwork/cdc.md), reconcile duplicate commits and
  recover a filtered subscription after a schema change and a conflicting local write.
- **Replication slots.** [Forecast WAL pressure](fieldwork/slots.md), track a stalled catalog horizon and account for
  missing receipts after rebuilding each consumer.
- **Replication.** [Reconcile the till after promotion](fieldwork/quorum.md). Compare commit waits, route fresh reads
  and measure the cost of keeping a standby report alive.
- **Physical integrity.** [Diagnose a failed page read](fieldwork/integrity.md). Compare checksum and structural checks,
  choose an index rebuild or a restore and verify every receipt.
- **Point-in-time recovery.** [Repair five destructive changes](fieldwork/pitr.md) on a running service. Preserve later
  sales and check how much data and time each repair costs.
- **Incremental backups.** [Protect a backup chain](fieldwork/incremental.md) and restore the newest reachable receipts
  after losing a parent, a file or a WAL segment.
- **Full volumes.** [Recover a full volume](fieldwork/quota.md) after table, temporary, log and WAL growth. Trace
  monitor downtime, alert delivery and recovery after restart.
- **Routine maintenance.** [Recover a pinned parcel table](fieldwork/maintenance.md), set age warnings and compare
  sampled lock durations and space across five operations.
- **Application rollout.** [Migrate parcel weights](fieldwork/operations.md#application-migrations) with two clients.
  Roll back while a write is in flight and catch a unit error before dropping the legacy column.
- **Streaming reads.** [Route a manifest read](fieldwork/stream.md) around a stale standby, release a held snapshot and
  verify COPY backpressure, memory use and cleanup after a disconnect.
- **Transactional outbox.** [Reconcile shipments](fieldwork/outbox.md) across publisher and consumer crashes. Track
  claims, stale workers, poison messages and duplicate deliveries through recovery.
- **Request replay.** [Reconcile a booking](fieldwork/replay.md) after a lost COMMIT reply. Check the durable debit and
  bound retries after competing writes.
- **Connection pooling.** [Trace tenant lookups](fieldwork/pooling.md) through direct connections and three PgBouncer
  modes. Predict what survives backend reuse and check both releases.
- **Node service.** [Keep dispatch responsive](fieldwork/service.md) while a worker publishes tickets. Measure queries
  per HTTP request and recover from a pool leak.
- **Client protocol.** [Trace a ticket lookup](fieldwork/libpq.md) with libpq. Recover from cancellation and pipeline
  errors, compare ECPG and reclaim orphaned receipts.
- **Resource budgets.** [Check a stock replay](fieldwork/budget.md) against repeated baselines. Measure peaks, temporary
  files and bloat while tracking vacuum progress.
- **Crash recovery.** [Track a stock count](fieldwork/wal.md) through buffer eviction and two deliveries. Compare WAL
  images and recover committed stock after an immediate stop.
- **Server processes.** [Follow a live query](fieldwork/executor.md#follow-a-live-query) through view expansion and
  parallel execution. Match workers, maintenance processes and waits to Linux PIDs and server logs.
- **Change assessments.** Submit the full tab in Workshop. See [stockroom and till exercises](fieldwork/changes.md) for
  grading, backfills, functions, procedures and triggers.
- **Performance fieldwork.** Run `docker compose --profile fieldwork run --rm benchmark` to compare measured latency
  distributions for the same lookups before and after indexing. Follow the
  [executor source tour](fieldwork/executor.md#trace-the-executor) to trace how LIMIT affects the work of a scan and a
  sort.
- **Browser labs.** [Enable on-demand containers](#browser-migration-lab) for a server migration and
  [ten production rehearsals](#browser-rehearsals).
- **Migration fieldwork.** Run `./fieldwork/run.sh move` to
  [compare serial and parallel transfers](fieldwork/operations.md#moving-between-servers) and repair a selective restore
  on separate PostgreSQL 17 and 18 servers.
- **Migration recovery.** Run `./fieldwork/run.sh transfer` to
  [interrupt a restore and rehearse fallback](fieldwork/operations.md#recovering-an-interrupted-migration) before and
  after customers place orders on the new server.
- **Operations notebook.** Follow [the measured labs](fieldwork/operations.md) for blocking, retries, privileges,
  vacuum, backup, promotion and the second restore point.
- **Recovery fieldwork.** Run `docker compose --profile fieldwork run --rm recovery` for a real crash and named-point
  restore in an independent PostgreSQL cluster. Compare the printed receipts with your predictions.
- **Final assessment.** Start one of the [six independent projects](fieldwork/projects/README.md) in a blank SQL file.
  They have separate automatic checks and review criteria.
- **Verification.** Run `./tests/verify.sh` to check the course through HTTP and UIDEX WebSockets in a temporary Compose
  project on PostgreSQL 17.12. Use `./tests/verify.sh 18` for 18.7 or `./tests/verify.sh both` to run both in sequence.
  Each run checks the versions of both database servers, uses its own fixtures and verifies saved progress after a
  restart. The smoke checks use pinned Linux amd64 images and a private network. Run the migration lab separately.

The 530 exercises include 264 result queries, 31 database changes, 81 executable scripts, 17 investigations, 117
decisions, 19 matching sets and one on-demand migration lab. The six projects and terminal labs are separate.

The roadmap below describes the learning goals. The app contains twelve campaign quests, six internals investigations
and ten advanced studios alongside Practice, Drills, Workshop, Reports, Decisions, Matching and Programs. Result
challenges check column names, values, duplicates and requested ordering. Investigations check recorded SQL experiments
and a conclusion. In `two-counts`, record the six observed counts instead. Free-text explanations still need human
review. The worked review lets you evaluate the reasoning in your notes.

### Save a SQL attempt

For a result query, database change, program or investigation, open **Attempt record** in the quest brief. Rebuild the
workbench first if you need a known fixture. Describe the starting state and predict the result. Choose **Start
attempt** to lock both fields before running SQL. After submitting, record the measured result, reasoning, help used and
cleanup. Keep using **Notes** for investigation answers. Choose **Preview attempt** and **Export attempt** before
leaving the quest or reloading. The attempt fields live only in the open view. Casebook saving and grading work as
usual.

The JSON lists the PostgreSQL version, fixture files, rebuilds, submissions and missing evidence. A reused workbench can
contain earlier edits and its scale may be unknown after a restart. Workbench runs come from the last 200 retained
casebook entries for that quest, filtered to runs saved since Start. They can include another client’s work and omit
some errors. The preview omits result values, full plans and grader messages. It withholds fields containing common
credential patterns. Use synthetic data and check SQL and notes for secrets before sharing. Submissions and help flags
describe this view. Reviewers still need to evaluate the explanation and establish independent work.

### Save a decision or matching attempt

Open **Attempt record** before checking an answer. Enter a changed assumption and predict both outcomes. For a blind
repeat, have a reviewer assign the change before you open the field guide or feedback. Choose **Start attempt** to lock
both fields. In **Case notes**, justify the choice or each pair and explain a tempting mistake. Each check captures
those notes and the selections in prompt order. The app grades recognition only. Compare the feedback with your
prediction, explain the changed case, cite a versioned source by section and disclose all help, including prior
attempts. Describe the reset or what remains in the draft.

**Retry from blank** clears selections, feedback and the current assistance flag. It keeps case notes, completion and
the open record, including earlier checks, field guide use and retry times. **Preview attempt** and **Export attempt**
before leaving. The JSON contains the static case and the course server version for context. No database changes need
cleanup. Check the preview for secrets as you would for SQL. **Discard attempt** clears only the open record. Start a
new record and clear old notes before a fresh case. The casebook saves notes separately.

#### Review conceptual reasoning

Review the original notes before reading corrections. Require an accurate claim, evidence tied to the relevant release,
a rejected alternative and a prediction that follows from the changed facts. Accept equivalent reasoning in the
learner’s own words. Ask for another blind case if the answer depends on hints, repeated guesses or a correction. Record
any eventual decision under the [ledger rules](manual/LEDGER.md#review-an-entry).

| Topic         | Ask the learner                                                   | Evidence to look for                                                                                   |
| ------------- | ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| History       | What changed, when and why does that matter here?                 | A dated source, the earlier behavior and a consequence. Separate documented motivation from inference. |
| Conventions   | Which part is customary and which part is required?               | A valid departure from the convention and a violation of an actual rule, with consequences for each.   |
| Terminology   | How would you distinguish the two closest terms in a new example? | A defining property and a counterexample that separates the terms.                                     |
| Design limits | Under what assumption does the design stop working?               | An explicit invariant, a boundary case and a defensible alternative with its trade-off.                |

For `optional-code`, accept a trace showing that a second missing code collides within a stall while the first remains
legal. A learner could also contrast the two duplicate policies using ordinary and null-equal uniqueness. If many
missing codes are allowed, ordinary uniqueness works. Reject the claim that it already blocks a second NULL. For
`match-contracts`, accept a lookup whose rate changes between statements as a reason to choose STABLE over IMMUTABLE.
Reject an explanation that confuses a promise about repeatability with skipping calls on NULL input, even when the
selected labels are correct.

### Save a fieldwork attempt

Use the offline journal alongside the usual scripts or browser controls. Pick an ID from the
[inventory](audit/course.tsv) with kind `lab`, `rehearsal`, `project`, `terminal` or `source`. Browser rehearsals and
their terminal equivalents share an ID. Run from the repository root with Node 26 and dependencies installed. Keep the
files in a private directory outside the repository.

```sh
work=$(mktemp -d)
node fieldwork/attempt.ts start bank "$work/first.draft"
# Run the project and save the SQL and checker output before continuing.
node fieldwork/attempt.ts finish "$work/first.draft" "$work/first.json"
node fieldwork/attempt.ts check "$work/first.json"
```

Enter one line per prompt. Before running the task, give the exact release(s), setup, seed or fixed input revision,
prediction and baseline. For [bank](fieldwork/projects/README.md#banking-ledger--bank), predict whether two concurrent
copies of the same request will debit 40 once or twice from 100. Keep the draft. After the run, include commands in
order, failed attempts, measured results, reasoning, help used and how you checked cleanup. Reference local files by
name and line or field. Keep the referenced files with the record.

- For `migrate-shop` and rehearsals, stop the lab and download evidence before resetting or starting another case.
  Include source and destination versions, the initial mismatch and the verifier's final observations.
- For projects and terminal runs, retain inputs, client output and state checks, including any failed assertions. Keep
  the matching project log row where applicable.
- For source tours, retain the source version, query, plan and trace or diagnostic counter. Show the effect of changing
  the query and how you restored the original build.

Use synthetic data. Remove secrets before typing or saving transcripts. The journal rejects common credentials and URLs
and refuses to overwrite files. It never reads referenced evidence. Inspect each file before sharing. A missing field or
suspected secret requires a retry of that step. The check validates the record structure only. The files are editable
and do not prove timing, correctness or independence. The journal awards no credit.

#### Review and repeat

Reproduce the baseline from the recorded inputs. Compare the prediction with the actual outcome and ask why a plausible
wrong approach fails. Accept another implementation if the observations support the same invariant. For bank, check two
balanced postings, final balances of 60, 40 and 0, and no changes after a rejected overdraft. A conserved total alone
would also admit a double debit. Require evidence of cleanup and an explanation of how a retry after a lost reply avoids
a second transfer.

Have a reviewer assign a changed case before revealing hints. Start clean, without old answers. Use a new fixture or
seed and capture a new prediction. The repeat links back to the prior attempt ID. Report assistance even on a repeat.
Ask for another blind run if evidence is missing or the solution relied on guidance. Apply the
[ledger rules](manual/LEDGER.md#review-an-entry) to any later review.

```sh
node fieldwork/attempt.ts repeat "$work/first.json" "$work/retest.draft"
# Run the changed case from blank and retain separate evidence.
node fieldwork/attempt.ts finish "$work/retest.draft" "$work/retest.json"
node fieldwork/attempt.ts check "$work/retest.json"
```

### Practice and independent retests

Each skill has a four-step path. Search for an ID below. Start with a **Focused** exercise and open its **Field guide**
for a worked example. Follow the link above the brief to **Debug** a broken starter. Try **Independent** from a blank
editor. Come back later to **Transfer** the skill to a different schema. You can enter at any step.

| Skill              | Focused            | Debug                | Independent          | Transfer                |
| ------------------ | ------------------ | -------------------- | -------------------- | ----------------------- |
| Fundamentals       | `guest-label`      | `null-audit`         | `priority-list`      | `ticket-fees`           |
| Joins              | `neighbors`        | `event-union`        | `both-events`        | `vacant-shows`          |
| Analytics          | `ordered-bag`      | `paid-median`        | `price-steps`        | `seat-revenue`          |
| Advanced           | `next-page`        | `first-event`        | `top-two`            | `venue-tree`            |
| Types              | `ferry-list`       | `berth-clash`        | `local-days`         | `guest-tags`            |
| Mixed              | `match-mixed`      | `repair-line-credit` | `district-exposure`  | `venue-statements`      |
| Modeling           | `paired-reference` | `paired-address`     | `vendor-links`       | `research-observations` |
| Plans              | `folded-lookup`    | `prefix-repair`      | `normalized-address` | `telemetry-deltas`      |
| Transactions       | `key-share`        | `lock-strength`      | `hold-dispatch`      | `specimen-snapshot`     |
| Operations         | `writer-grants`    | `grant-repair`       | `public-projection`  | `journal-access`        |
| Server programming | `table-output`     | `running-quota`      | `rate-calendar`      | `flight-connection`     |
| Writes             | `match-writes`     | `refund-repair`      | `replay-credit`      | `library-amnesty`       |

The first five paths use the ticketing database for their retests. Other retests include an astronomy log, satellite
telemetry, museum specimens and a library amnesty. Each executable script runs against its own starting schema.

In **Reports**, write SQL from a blank tab or repair a supplied query. The grader runs your query against the visible
and hidden fixtures. For example, search for `fk-index-audit` to find foreign keys without a suitable index. Then try
`receipt-seek` in **Decisions** to choose the index order for a limited lookup. Each decision gives feedback on the
selected answer. Use the case notes to explain your choice and compare your reasoning with the review.

### Moving from MariaDB

Search for **MariaDB migration** to see ten graded reports. Each pair starts with PostgreSQL that runs but changes the
original result. Repair it, then solve a blank-editor problem on another dataset. All submissions run on PostgreSQL 17.
Each brief describes the relevant source behavior or SQL mode.

| Skill        | Repair                                       | Retest                                               |
| ------------ | -------------------------------------------- | ---------------------------------------------------- |
| Fundamentals | `port-routing-label` preserves NULL labels   | `port-plan-order` reproduces FIELD priority          |
| Joins        | `port-guest-pairs` compares nullable keys    | `port-sold-minus-held` removes held events           |
| Analytics    | `port-capture-list` limits each ordered list | `port-course-leader` resolves tied winners           |
| Advanced     | `port-page-slice` keeps page boundaries      | `port-return-network` terminates cyclic recursion    |
| Types        | `port-calendar-age` counts calendar days     | `port-crate-fractions` preserves fractional division |

### Hands-on database labs

Every skill has a **matching** exercise. In **program**, choose a skill below, inspect the starting schema and submit a
complete SQL script. Each submission uses a disposable PostgreSQL 17 database. Session B runs automatically when a task
needs a second connection.

| Skill        | Scripts | Try first          | What the grader checks                                                               |
| ------------ | ------: | ------------------ | ------------------------------------------------------------------------------------ |
| Modeling     |      14 | `shift-swap`       | A duplicate must fail by default and a deferred swap must succeed.                   |
| Plans        |      13 | `ordered-receipts` | Inspect the actual index definition and test whether it supports a sort-free lookup. |
| Transactions |      10 | `busy-dispatch`    | A competing clerk locks a different job on the second run.                           |
| Operations   |      10 | `restore-serial`   | Resume generated IDs after two separate imports.                                     |
| Writes       |       2 | `refund-repair`    | Equal refunds apply once each, and a replay handles new arrivals.                    |

Under **Reports**, the ten unfamiliar Mixed scenarios now use real tables. A saved solution that reconstructs the old
visible rows with VALUES can fail on hidden data. Keep the query logic and read from the supplied tables. The seven
Operations reports in **Production evidence** use synthetic incident records. Match them to
[the live rehearsals](fieldwork/operations.md#practice-before-the-rehearsals).

### Server programming

Filter **Skill** by **Server programming**. Switch **Assessment** to choose a learning activity.

- **decision** offers 30 multiple-choice cases. Start with `fee-overflow` to predict how integer arithmetic can fail.
- **matching** offers eight sets. Try `match-contracts` to connect a function’s behavior to its declaration. Use each
  option once. Checking a partial solution is disabled, and choosing an option again moves it to the new row.
- **program** offers 32 hands-on assignments. Start with `freight-brackets`. Inspect **Starting schema and data**, write
  the full routine in **SQL definitions**, then choose **Submit program**. Try a load of 49 kg on paper before checking
  your answer. A failed check identifies the behavior to revisit.

Each program gets a fresh PostgreSQL 17 database and a restricted login. The lab creates the `counter` schema and loads
the fixture. Submit up to twelve routine definitions, trigger declarations, routine privilege statements or function
alterations together. The checks share one session and the database is discarded afterward. Drafts and notes stay in the
casebook. For an integrated challenge, complete the
[three till commissions](fieldwork/changes.md#three-server-programming-commissions).

### Assistance and retries

Revealing a hint, opening a worked solution or reading the field guide in a decision or matching set marks the attempt
assisted. **Assisted solves** shows quests whose latest successful attempt used that help. **Retry from blank** opens an
empty SQL tab and keeps notes, prior tabs and completion. Assistance is a study aid based on what you open, not
proctoring.

The roadmap is a reading guide. For example, the alternative DISTINCT ON query in Three seals is optional, while The
last good seal grades the chosen payment. Index design alternatives in reviews and source tracing remain self-study
unless an objective asks for evidence.

## Browser migration lab

The optional **Labs → Move the market to PostgreSQL 18** quest runs a real offline migration between two disposable
servers. The normal startup leaves Docker access disabled. For a trusted, single-user local installation, run

```sh
docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh 17.12)"
docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh 18.7)"
docker compose -f compose.yaml -f compose.labs.yaml up -d --build
```

Open [the migration quest](http://127.0.0.1:8000/#/migrate-shop) and click **Start lab**. The manager creates a private
network, a PostgreSQL 17.12 source, an empty PostgreSQL 18.7 destination and a PostgreSQL 18.7 client. The lab images
use Linux amd64 digests from the [manual inventory](manual/postgres-image.sh). The browser console runs one supported
command at a time. Use **Command reference** for inspection queries and **Worked migration** for the dump and restore
commands. Compare the orders, then click **Verify migration**. Verification saves completion in the existing casebook
(Turso if configured). The command draft and notes are saved like other quests. Use synthetic data only and never type
secrets into the console.

Start a [fieldwork record](#save-a-fieldwork-attempt) for `migrate-shop` before copying. Predict what a row count could
miss. Verify the empty target first, then try listing the dump without restoring it. The archive can list every table
while the destination is still empty. After the worked migration, compare both order counts and totals (six orders worth
136.75 in the guided shop). Verification checks the original rows, logged tables, indexes, keys and sequence state. A
fresh client also writes a test order, checks its total, tries an invalid quantity and checks deletion of its lines. It
rolls back using explicit IDs so a repeat check leaves identity sequences untouched. Explain when to switch writers and
how to fall back if checkout fails.

After passing, choose **Start independent retest**. The manager creates a fresh shop with changed orders and a blank
destination. Inspect and migrate it without the worked commands. Guided drafts and notes stay hidden during the retest.
Retest input is temporary. Verification records an unassisted solve in the casebook. Review the decision separately. For
this [fixture revision](lab-manager/manager.mjs), the report's total row count determines the seed. Each visitor adds
three rows to the [18-row shop](lab-manager/seed.sql). With `n = (rows - 18) / 3`, each additional order costs
`100 + 401*n + customer_id` cents. Save the report and revision together. The browser chooses a new size on each retest.

Use **Stop lab** and then **Download evidence** for a JSON report that includes cleanup. Downloading while the lab runs
gives a snapshot. The report includes server versions, source row count, command summaries, failures, integrity checks
and simulated downtime from lab readiness to the first successful verification (or elapsed time if unverified). That
interval includes thinking time. The manager keeps only the latest attempt in memory, with up to 100 events. Download it
before starting another attempt, resetting or restarting the manager. Reports exclude raw console output, credentials
and notes.

The lab is shared across tabs. Refresh to reconnect. **Reset lab** recreates the databases. **Stop lab** removes the
environment. Both discard the archive. Inactive labs expire after 30 minutes by default. Set `LAB_IDLE_SECONDS` before
starting Compose to change the timeout. Checking status does not extend it. Stop the stack with

```sh
docker compose -f compose.yaml -f compose.labs.yaml down
```

Only the dedicated manager mounts `/var/run/docker.sock`. Set `LAB_DOCKER_SOCKET` to the host socket path if different.
Access to a rootful Docker daemon effectively grants host root privileges. Review the manager before enabling it. Keep
the app bound to loopback and do not use this configuration on a shared or public server. The manager has no published
port. It accepts fixed operations over a private Compose network. Learner containers have no socket, host directory
mounts or course credentials. The console accepts a limited set of PostgreSQL commands. Restarting the manager discards
active labs and cleans up resources belonging to its Compose project.

To test the full browser flow, install the project dependencies and Playwright Chromium, then run `./tests/migration.sh`
with Node.js 26 LTS. This opt-in test uses the Docker socket, a temporary Compose project, a random loopback port and a
local casebook. It checks all ten rehearsals in both modes, guided and independent migrations, verification, evidence
downloads, saved completion and idle expiry. It forces a one-second rehearsal timeout, kills and restarts the manager
with an active shop, and checks cleanup on graceful shutdown.

### Browser rehearsals

Enable the [optional manager](#browser-migration-lab) above. For the pg_upgrade comparison, build the local image
containing both PostgreSQL versions once, and rebuild it after updating either base image.

```sh
docker build --network none -t ledger-compare:17-18 - < fieldwork/compare.Dockerfile
```

Open [Production skills → Production rehearsals in the browser](http://127.0.0.1:8000/#/migrate-shop?lab=backups). The
**Browser lab** menu also switches back to the offline migration. Stop any running shop migration before a drill. Pick a
[scenario](fieldwork/operations.md#browser-labs), predict the outcome and choose **Run guided rehearsal**. Compare the
observations with the expected invariant. **Verified** means the script assertions and the template's evidence checks
passed. Inspect measured budgets separately, particularly RPO and RTO.

Use the [journal](#save-a-fieldwork-attempt) before clicking either button. Record the scenario and mode first. If the
new size is unknown, predict relative to the starting count and add the measured count when finishing. The guided result
shows the expected outcome and walkthrough. On a changed run, write your diagnosis before reading the invariant in the
download. Cite the failed control, the client's response and the resulting data in the original log.

Download the JSON before the next rehearsal. It includes pinned releases, scenario, invariant, equivalent terminal
command, synthetic row count, script output, verification and cleanup status. The manager retains one rehearsal report
in memory, separate from the migration report. **Repeat on changed data** starts fresh with a different row count and
hides the guide in the result. Write your own incident analysis and repeat independently before moving to the
[advanced roadmap](TODO.md). These automated runs leave course completion unchanged.

Only a template name and a run mode reach the manager. It executes packaged fieldwork scripts as the postgres user.
Standalone drills have networking disabled. Server moves and the upgrade use a private internal network. The backup
drill isolates the private key from the source and removes the source before two clean restores. A read-only helper
keeps separate Linux tmpfs volumes mounted for ciphertext (128 MiB) and key escrow (1 MiB). The restores also mount them
read-only. They share a Docker host, so this drill simulates off-site storage. Set `LAB_REHEARSAL_SECONDS` to a whole
number from 1 to 90 to shorten the default 90-second deadline. The manager stops the run before cleanup and removes its
labeled containers, networks and temporary volumes on success, failure or restart. The comparison image remains cached
on the host.

## Production skills path

Start with one incident. The closing backup contains receipts 1, 2 and 3 worth 40, 70 and 10 coins. A clerk deletes
receipt 2 and commits. Later, receipt 1 is corrected to 45 and receipt 4 arrives for 15. What should the balance be
after repair? Which changes would be lost by replacing the live database with the closing backup?

Run `./fieldwork/run.sh rescue` from the repository root with Docker available. Read [the commands](fieldwork/rescue.sh)
and predict the result before each step. The script creates a custom-format logical backup, restores it into a separate
inspection database, stages only the missing row and checks every value before committing. Look for one insertion on the
first pass, zero on retry and four final rows totaling 140. Try a conflicting value for receipt 2 in a copy. Explain why
silently overwriting it would be dangerous.

Continue in this order. The app provides two SQL sessions and the casebook. Terminal exercises use disposable PostgreSQL
containers and leave the course database alone.
[Install client and server packages](fieldwork/operations.md#install-postgresql-packages) or
[build and verify both servers](fieldwork/operations.md#build-postgresql-from-source).

| Skill                                         | Where to practise                                                                                            | Evidence to keep                                                                                                             |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------- |
| Recover after a crash or an accidental commit | The last durable receipt, then [both recovery points](fieldwork/operations.md#an-independent-recovery-point) | Distinguish missing uncommitted data from committed data excluded by the recovery target. Record survivor IDs.               |
| Ship a compatible schema change               | Below zero, Replay the delivery, [backfill](fieldwork/changes.md), then `./fieldwork/run.sh rollout`         | Predict the lock timeout, check the original reader during rollout and prove old and new values agree.                       |
| Diagnose latency                              | The clerk who must wait, Two keepers on watch, then [contention and benchmarking](fieldwork/operations.md)   | Separate lock wait time from query work. Capture blocker IDs, retry outcome, plan estimates, buffers and write cost.         |
| Operate and secure a service                  | The port after the storm, then `./fieldwork/run.sh operations`                                               | Verify role denials, connection exhaustion, vacuum behavior, dump restoration, physical backup, lag, catch-up and promotion. |
| Make a decision without a walkthrough         | [Production incident and multi-tenant projects](fieldwork/projects/README.md)                                | Deliver a tested change, incident report, rollback evidence and independent retest.                                          |

In the [application migration](fieldwork/operations.md#application-migrations), a reader blocks the first DDL attempt.
Identify SQLSTATE 55P03 before retrying. Observe both clients during the backfill and explain why a batch can update
zero rows while work remains. Record the invalid index repair and the last point where the old client can return.

**Recovery limits.** A committed delete survives normal crash recovery. The point-in-time exercises use an earlier
physical base backup and archived write-ahead log (WAL) through the chosen target. A replica can replay a bad change.
Without a suitable retained copy or history, the missing data may be unrecoverable. Before each drill set a recovery
point objective (acceptable data loss) and recovery time objective (acceptable downtime). Time the restore through
business verification and compare both results with your objectives.

**Further practice outside these labs.** Use a staging environment to test scheduled off-site backups, encryption and
key restoration, archive gaps, alert delivery, connection pooling, major-version upgrades and provider-specific failover
procedures. Local drills cannot establish production recovery times or certify a deployment.

## Store course progress in Turso

The casebook stores completed exercises, SQL drafts, notes, conclusions, assistance flags, plans and up to 200 runs per
quest. With Turso enabled, this data goes to your Turso database. PostgreSQL still runs the exercises locally. Browser
preferences, open SQL tabs and backups of unsaved drafts stay on that device. Anyone using the same Turso database
shares one learner profile. Use a dedicated database and avoid putting secrets in SQL or notes.

### Configure the connection

Create `.env` next to `compose.yaml` using [.env.example](.env.example) as a template. If the file exists, edit it in
place. Supply a database URL and a token with permission to create tables, read and write.

```dotenv
TURSO_DATABASE_URL=libsql://your-database.turso.io
TURSO_AUTH_TOKEN=your-database-token
```

Keep the token server-side. Git and Docker builds ignore `.env`. Compose passes both settings to the app at runtime, and
`pnpm start` loads the file for local development. Reserve `DATABASE_URL` and `PROGRAM_DATABASE_URL` for PostgreSQL.
Setting only one Turso variable causes startup to fail.

### Move an existing local casebook once

Skip this section for a new learner or when connecting another computer to a populated Turso database. To copy your
current Docker volume into an **empty** Turso casebook, let draft saves finish, then run these commands from the
repository root before starting the updated app.

```sh
docker compose build app
docker compose stop app
docker compose run --rm --no-deps app node server/import-casebook.ts
```

The importer reads `/var/lib/ledger/casebook.sqlite3` without changing it. It copies the casebook tables in one
transaction and refuses to merge into a casebook that already has rows. Check the reported row count. If the import
fails, resolve the error before continuing. For a host installation, set `STATE_DIR` to the local casebook directory and
run `node --env-file=.env server/import-casebook.ts` instead.

### Start and verify

```sh
docker compose up -d --build --wait
curl -fsS http://127.0.0.1:8000/api/health
```

Look for `"casebook":"turso"` in the response. Open the course, check a saved exercise, then reload in another browser
to verify that the server returns the same progress. After rotating the token, update `.env` and run
`docker compose up -d --force-recreate app`.

Turso requires network access. A connection failure does not switch storage automatically. The browser keeps a backup of
unsaved drafts. To return to local SQLite, remove or blank both Turso settings and recreate the app. This opens the
original local casebook in the `ledger_progress` volume. Changes made in Turso stay there and do not sync back to the
local file. Keep the volume if you want to retain the original copy.

## Workbench and development

Open **Show tables** to browse the quest schema. Clicking a table opens a Data tab. Use a SQL tab for Explain and
Submit. Loading a guided step opens a new tab in the indicated session. SQL tabs are saved in this browser by quest and
session. The casebook saves the active SQL, notes, completion, the latest 200 runs per quest and captured plans in local
SQLite or Turso.

Switching between A and B keeps both PostgreSQL sessions alive. Each uses a dedicated SQL backend and a metadata
connection. Use `SELECT pg_backend_pid()` to identify the SQL backend. Stop targets only the running session. Idle
transactions expire after 15 minutes. After losing a connection, check which writes persisted before rerunning anything.
Use `ROLLBACK` to clear a failed transaction.

The Node.js 26 LTS process serves the React build, course API and UIDEX at `/rpc`. Keep this single-learner workshop on
loopback. The server provisions restricted PostgreSQL roles and checks submissions against separate read-only visible
and hidden fixtures. Grading compares up to 100,000 rows, independently of grid pagination. Existing Compose database
and casebook volumes are reused.

Run `pnpm lint` for ESLint and `pnpm format:check` for Prettier. Apply fixes with `pnpm lint:fix` and `pnpm format`. All
formats use four spaces per level and a 120-column print width. Run the formatter after dependency updates to restore
indentation in the generated lockfile.

For local development, use Node.js 26 LTS and the pnpm version in `package.json`. Run `pnpm install --frozen-lockfile`,
`pnpm test` and `pnpm build`. Set `DATABASE_URL` to a dedicated PostgreSQL 17 database with provisioning privileges and
`pg_stat_statements` preloaded. For program submissions and full integration and browser tests, set
`PROGRAM_DATABASE_URL` to an administrative connection on a **separate disposable PostgreSQL 17 instance** with
permission to create databases and login roles. Compose provisions the `programs` service automatically with temporary
storage and no published port. Use this course on a trusted local machine. Set `STATE_DIR` to the casebook directory and
run `pnpm start`. For live editing, run `pnpm dev` in another terminal. Vite proxies HTTP and WebSockets to port 8000.

Compose gives the course database and program grader separate internal networks. Only the app joins both. The course
database retains its local development login and volume across restarts. The program server creates a new password each
time it starts and shares it through a 1 MiB tmpfs volume mounted read-only by the app. The grader discards its
databases on restart. Use `sh tests/stack.sh` to check both behaviors in a separate Compose project.

Prefer `./tests/verify.sh` for isolated integration checks. For a direct replay, point `DATABASE_URL` at a
**disposable** database. Both `pnpm test:integration` and `pnpm test:browser` rebuild quest schemas. Run them separately
after building. Install Chromium with `pnpm exec playwright install chromium` or set `CHROMIUM` to its executable path.

## Editing the course

[course.json5](content/course.json5) lists the topics in display order. Each `include` entry loads one file from the
lowercase track folder. For example, `"first-three"` under `Campaign` loads
[first-three.json5](content/campaign/first-three.json5). Keep existing filenames stable because saved progress uses the
filename without its extension as the quest ID.

To add a topic, copy a similar file, give it a unique lowercase hyphenated name and add that name to the appropriate
`include` list. The index supplies the track and act. Walkthrough steps default to session A and action `run`, so
`{ sql: "BEGIN;" }` is enough. JSON5 allows comments, unquoted keys and trailing commas. Run `pnpm test` to validate the
course, then restart the server or rebuild the Compose app to load changes.

For a practice path that spans several tracks, add four IDs in [paths.json5](content/paths.json5) in Focused, Debug,
Independent and Transfer order. Supply the worked example for the first field guide. The original Drills files declare
their prerequisites directly. A Debug script needs a runnable `starter` that fails a behavioral check. Independent and
Transfer scripts start blank.

For programming exercises, copy [freight-brackets](content/programs/freight-brackets.json5). Each check ends with one
boolean row. The optional `notifications` list specifies channel and payload strings in delivery order, with an empty
list asserting silence. Keep grader checks out of the public quest response. For matching exercises, add an ID, title
and rows of prompt, answer and explanation to [the matching set](content/sets/program-matches.json5).

## Campaign map

| Act                        | Modules | What brings you back to the database                                                                                                                                                                                                         |
| -------------------------- | ------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| I · The extra receipts     | 1–4     | Reconcile Isha’s ledger and give each merchant a statement they can check. Your corrected report becomes the one the market runs at opening time.                                                                                            |
| II · The queue at the gate | 5–8     | Niko, the ferry dispatcher, needs one order while a boat is unloading. Isha needs every order for tonight’s settlement. Try an index on a copy of the ledger, replay both jobs and the incoming cargo batch, then decide whether to keep it. |
| III · The lantern fair     | 9–11    | One popular stall takes most of the orders. Yesterday’s fast lookup slows down and two clerks are waiting on the same payment. Use the plans, session activity and your earlier measurements to piece together what happened.                |
| IV · The second port       | 12      | A neighboring port adopts your ledger. Its trading patterns differ. Lead the investigation independently and hand the next keeper a tested fix and instructions for reversing it.                                                            |

After the campaign, the advanced studios become optional commissions. Take a cartographer’s commission to study
hierarchical trade routes with recursive SQL, or help a warehouse keeper decide how to partition years of cargo events.
The quest log lists the SQL skill, prerequisites and completion evidence alongside each title so you can go straight to
what you want to learn.

## What you will be able to do

Given a feature request such as “show each customer’s most recent paid order,” define exactly which rows belong in the
result, write SQL a teammate can review, measure its behavior on representative data, and defend a change with evidence.
The final assessment gives you an unfamiliar workload so you can test whether those skills transfer.

The course is self-paced. Each core module has a challenge you can attempt first. A pass records your progress and keeps
the worked examples available for review. The focus is query engineering, with database internals and operations taught
where they explain query behavior.

## Learning roadmap

This route assumes intermediate SQL experience from MariaDB and school coursework. Use familiar SELECT, JOIN and GROUP
BY exercises as a placement check. If you can explain the grain and pass the edge cases, move directly to the PostgreSQL
bridge. There, rewrite a familiar report with FILTER, compare DISTINCT ON with row_number() for latest-per-group
selection, and inspect how PostgreSQL sorts NULLs. Each tuning module pairs a selective API request with a broad
analytical report on the same schema.

| Module | Focus                                                                              | Practical checkpoint                                                                                                                                                                                                 |
| ------ | ---------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1      | Schema exploration, types, keys, constraints, NULL, filtering, ordering and limits | Explore a shop database. Count orders and the customers who placed them. Return a deterministic latest page when timestamps tie.                                                                                     |
| 2      | Clean SQL and result contracts                                                     | State what one output row represents. Refactor a billing report with explicit columns, meaningful aliases, qualified names, and named steps. Review it against examples with missing values and boundary dates.      |
| 3      | Join cardinality, outer joins, semi-joins and anti-joins                           | Fix revenue doubled by joining order items and multiple payments. Show the intermediate counts, preserve unpaid orders where required, and explain why the fix works.                                                |
| 4      | Aggregation, windows, subqueries, CTEs and set operations                          | Write a monthly revenue report and a top-three-per-customer query. Specify tie handling, window frames, and which months appear when there is no activity.                                                           |
| 5      | Table measurements, selectivity and repeatable baselines                           | Inventory exact and approximate table counts, table and index size, and frequent versus rare values. Record baseline plans and timings for two customer segments.                                                    |
| 6      | Reading execution plans                                                            | Trace a plan from its scans through joins, aggregates and sorts. Identify the first material estimate error, repeated work, and any temporary I/O. Predict how changing one parameter affects the plan, then run it. |
| 7      | B-tree indexes, multicolumn order, partial, expression and covering indexes        | Design an index for a filtered, ordered API request. Test common and rare parameters. Measure index size and batch insert cost before deciding to keep it.                                                           |
| 8      | Query rewrites and access patterns                                                 | Compare a date expression with a range predicate, offset with keyset pagination, and a correlated lookup with a set-based alternative. Verify semantics and measure where each approach wins.                        |
| 9      | Statistics, skew and growth                                                        | Grow and skew a dataset. Examine column statistics, run ANALYZE, then test extended statistics on correlated filters. Explain an estimate that improves and one that remains difficult.                              |
| 10     | Writes, MVCC, isolation, locks and maintenance                                     | Use two sessions to reproduce a blocked order update. Identify the blocker, shorten the transaction, and observe how updates, vacuum and visibility affect reads.                                                    |
| 11     | Workload diagnosis                                                                 | Rank statements over a measured interval by total execution time and calls. Investigate a frequent cheap query and a rare slow one. Use a client latency sample and active-session evidence to prioritize a fix.     |
| 12     | Independent capstone and review                                                    | Investigate a slow merchant dashboard with a correctness bug and a write-heavy endpoint sharing its tables. Submit corrected SQL, reproducible measurements, before/after plans, trade-offs and a rollback decision. |

## Inside PostgreSQL · Beneath the records office

Start this path alongside module 5. Isha counts 100 orders, keeps her transaction open, and asks Niko to record one more
sale. He commits it and counts 101. Can she count again and still get 100? Predict each answer, then replay the exchange
in two sessions under READ COMMITTED and REPEATABLE READ. In the latter, establish Isha’s snapshot with her first count.
This quest connects an ordinary SQL question to a physical one. Which row versions can PostgreSQL count for this reader?

| Enter after           | Question at the port                                      | Experiment and completion evidence                                                                                                                                                                                                                                                                          |
| --------------------- | --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Row counts, module 5  | How can two exact counts disagree?                        | Use the two-session script above. Draw a timeline of INSERT, COMMIT and both reads. Mark when each snapshot was established. Repeat with a rollback and predict both answers before running it.                                                                                                             |
| Plans, module 6       | How does a line of SQL become work?                       | Follow a payout query through parsing, analysis, view rewriting, planning and execution. Run it for a small stall and the entire port. Annotate one estimate and one actual measurement, then identify the input responsible for most of the work.                                                          |
| Indexes, module 7     | Where does a lookup go after finding an index entry?      | Trace a B-tree leaf entry to its row version on a heap page. Compare plans for a lookup that returns an indexed column and one that also needs a merchant note. For an index-only plan, record heap fetches on a freshly vacuumed fixture and after an update. Explain the result using the visibility map. |
| Skew, module 9        | Why did the nightly sort start using temporary files?     | Replay the same report at two session-local sort memory settings. Record sort method, temporary blocks, output rows and elapsed time. Predict the effect of adding a second sort or running several reports at once.                                                                                        |
| Writes, module 10     | Why does a ledger with a stable order count keep growing? | Update the same batch on two table copies with space reserved on each page. Give only one copy a B-tree index on the changed column. Compare HOT update counters and relation sizes, then hold and release an old snapshot during vacuum. Explain which space becomes reusable.                             |
| Operations, module 11 | What survives when the records office loses power?        | In a disposable cluster with synchronous commit enabled, commit one receipt and leave a second transaction open. Simulate an abrupt server stop, restart, check the visible receipts and inspect recovery logs. Sketch the roles of write-ahead logging (WAL), checkpoints and replay.                      |

Read the relevant engine chapter after making a prediction, then revise your explanation against the observed evidence.
[Query processing](https://www.postgresql.org/docs/current/query-path.html) ·
[Page layout](https://www.postgresql.org/docs/current/storage-page-layout.html) ·
[Heap-only tuples](https://www.postgresql.org/docs/current/storage-hot.html) ·
[Write-ahead logging](https://www.postgresql.org/docs/current/wal-intro.html)

### Where this can take you

- **Query and performance engineering.** Take the planner and application studios. Finish by predicting the crossover
  between an index lookup and a sequential scan, then finding it experimentally on the port’s data. This is the shortest
  route back to writing better SQL.
- **Database reliability and operations.** Take the transaction and operational studios. Finish by restoring a
  disposable port database to a chosen point in time and reconciling its ledger against known commits.
- **Database engine development.** If you want to see how PostgreSQL implements these decisions, use a debug build
  matching the lab version. Trace a sequential scan through the C executor, observe how LIMIT stops it from requesting
  more tuples, and add a diagnostic counter in your local build. Deliver a source walkthrough and a regression check.
  Familiarity with C and a debugger is the entry point for this optional branch.

## Advanced studios

After the core, choose a studio by the question you want to answer. Each opens with a challenge and ends with a fresh
dataset or parameter distribution. Work through all of them for breadth, or jump directly to a gap identified by your
capstone.

| Studio                                 | Investigation                                                                                                                                     | Evidence to produce                                                                                                    |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| Relational and temporal design         | Model subscriptions, currencies, time zones and effective dates. Compare constraints, generated columns, normalization and precomputed summaries. | A migration and queries that handle an overlapping subscription, a daylight-saving boundary and a refund.              |
| Analytical SQL                         | Build cohorts, retention, gaps and islands, rolling windows, grouping sets and a recursive hierarchy.                                             | A report with hand-verified denominators, missing periods and frame boundaries.                                        |
| PostgreSQL data types and search       | Query JSONB, arrays, ranges, full-text documents and trigram matches. Compare relational fields and specialized indexes.                          | An access-method comparison covering GIN, GiST and B-tree with representative operators, index size and update cost.   |
| High-volume event data                 | Partition by time, inspect pruning, compare BRIN with B-tree, and vary physical row order.                                                        | Plans for recent and historical ranges, a retention procedure and a documented scale where partitioning pays off.      |
| Planner internals                      | Investigate generic and custom prepared plans, correlation, join ordering, parallel workers, sort spills and hash batches.                        | A parameter matrix and a diagnosis that survives a change in data distribution.                                        |
| Application access patterns            | Compare N+1 requests, batching, prepared statements, streaming, keyset cursors and pooling.                                                       | Endpoint benchmarks with round trips, response size, server time and client percentiles measured separately.           |
| Write-intensive systems                | Explore HOT updates, fillfactor, WAL, autovacuum, COPY, upserts and lock-aware migrations.                                                        | A repeatable ingest benchmark and a migration rehearsal under concurrent reads and writes.                             |
| Transaction correctness                | Reproduce write skew, deadlocks and serialization failures in coordinated sessions.                                                               | A timeline, an invariant check and a bounded retry strategy tested under contention.                                   |
| Reusable SQL and permission boundaries | Design views, materialized views, functions, triggers, roles and row-level security for a multi-tenant report.                                    | Tests for tenant isolation and freshness plus plans under the actual application role.                                 |
| Operational depth                      | Investigate replica lag, long transactions, connection saturation and stale statistics. Rehearse a backup and restore of the lab.                 | An incident report that separates database wait time from query work and verifies restored data with a known workload. |

Apply each studio to a second domain such as ticketing or telemetry. The final portfolio should include a query review,
an API tuning investigation, an analytical report and a concurrency incident with enough evidence for a teammate to
reproduce each conclusion.

## Opening quest · Whose receipt is it?

Choose your first lead. **Visit the quay** and Niko shows you a single order paid in two installments. Start with its ID
and trace it across the join. **Stay in the records office** and Isha hands you the reporting query. Start by counting
the rows before and after each join, then find an example that explains the change. Both leads open the same SQL editor
and dataset. You can follow the other lead whenever you like.

Before signing the sheet, Isha will ask which orders it includes and how much each is owed. The fixture also includes an
unpaid order and two orders with the same total.

1. Predict how many rows a join from paid orders to their payments can produce. Write down the intended grain of the
   report.
2. Run this against the proposed shop schema. A payment row and an order are different units of measurement.

    ```sql
    SELECT
        count(*) AS joined_rows,
        count(DISTINCT o.id) AS represented_orders
    FROM
        orders AS o
        JOIN payments AS p ON p.order_id = o.id
    WHERE
        o.status = 'paid';
    ```

3. Count paid orders directly. Find IDs that appear more than once after the join and check for paid orders with no
   matching payment. Equal totals alone cannot establish that the same orders are present.
4. Return one row per paid order and its total captured payment amount, including zero when there are no captures. The
   grader checks IDs and amounts on a second dataset. A blanket DISTINCT or a sum of distinct amounts can hide a defect.
5. In module 6, revisit the same SQL on a larger fixture. Predict the largest intermediate result, inspect actual rows
   and loops, and compare a rewrite that aggregates payments before joining. Record whether the extra aggregation helps
   for one merchant and for all merchants.

## What to measure

| Question                      | Instrument                                                                                                                                         | Interpretation                                                                                                                                                                                          |
| ----------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| How big is this table?        | SELECT count(*) FROM orders for an exact count visible to the current snapshot. Use pg_stat_user_tables.n_live_tup for a quick estimate per table. | Record schema, table and observation time. A database contains many relations. Define which ones belong in an inventory and avoid double counting partitions.                                           |
| Did I return the right rows?  | Compare expected and actual results in both directions with EXCEPT ALL on fixed fixtures. Check order separately when the contract requires it.    | Counts catch missing or extra volume. Comparing values and multiplicities also catches a wrong row replacing a right one.                                                                               |
| Where did the work happen?    | EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) on a lab SELECT                                                                                            | Compare estimated and actual rows per invocation. Multiply actual rows by loops to estimate total node output. Follow buffer hits, reads and temporary blocks. Parent buffer totals include child work. |
| Did users see an improvement? | Repeated client timings plus planning and execution times from the server                                                                          | Hold seed, parameters, concurrency and cache conditions steady. Compare median and tail latency over enough runs, recording the sample size. Planner cost has its own units.                            |
| Is the change worth keeping?  | Interval deltas from pg_stat_statements, relation and index sizes, and a repeatable write workload                                                 | Compare calls and total execution time alongside latency, storage and write cost. A faster read can have a measurable price elsewhere.                                                                  |

EXPLAIN ANALYZE executes the statement. The app runs write exercises on disposable fixtures. A shared-buffer read may
still be served by the operating system cache. The plan viewer should preserve this distinction.
[Using EXPLAIN](https://www.postgresql.org/docs/current/using-explain.html)

The statistics labs distinguish current activity from cumulative counters and record the sampling interval and resets
when comparing snapshots. The lab database preloads pg_stat_statements and enables its extension.
[Monitoring statistics](https://www.postgresql.org/docs/current/monitoring-stats.html) ·
[pg_stat_statements](https://www.postgresql.org/docs/current/pgstatstatements.html)

## Interactive course design

**Learner experience.** The first shift doubles as placement. Each quest opens with a short scene and a choice of lead,
with the schema and editor one click away. Predict an outcome, run SQL, inspect results and submit evidence. A character
can point to a specific discrepancy in your result, then offer a hint on request. When the result passes, explain one
choice and file the SQL in your casebook. A later quest loads that work alongside a reference solution so you can
revisit your decisions. Save the current lead, attempts, plans and resolution locally. Scenes can be skipped or
replayed, and a direct challenge pass earns the same progression.

**Practice environment.** The workshop is a single-user local browser app with a small API and a real PostgreSQL
instance through Docker Compose. Use a pinned PostgreSQL major version chosen for the learner’s target. Keep progress
separate from the resettable exercise database. Use deterministic seeds, a tiny hand-checkable fixture, a larger skewed
fixture for plans, and independent sessions for concurrency labs. Give the runner lesson-scoped privileges,
cancellation, timeouts and a result display limit. The grader compares complete results independently of the display
limit.

**Assessment.** Correctness is a prerequisite for performance credit. Check duplicates, ties, NULLs, empty groups and
boundary values with hidden fixtures. Review readability using a short rubric covering grain, naming and clarity. For
tuning, evaluate the learner’s diagnosis, repeated measurements and trade-off explanation. Different machines and data
distributions can legitimately select different plans.

## Roadmap milestones

| Delivery                         | Acceptance check                                                                                                                                                                                                                 |
| -------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1. One playable quest            | Start locally, choose either lead in the receipt case, run SQL, receive a concrete counterexample, fix the payout sheet and get Isha’s sign-off. Resume the casebook after restarting and replay the other lead with fresh data. |
| 2. Foundations and clean SQL     | Complete modules 1–4 through the editor. Equivalent solutions pass hidden fixtures. Placement and review link to the relevant exercises.                                                                                         |
| 3. Performance workbench         | Switch data scale, inspect a real plan tree, and compare two saved runs with the same parameters. Complete the count, indexing, rewrite and statistics labs.                                                                     |
| 4. Operational labs and capstone | Run two independent sessions, inspect blocking, compare workload snapshots, and export a final investigation with SQL and evidence.                                                                                              |
| 5. Internals investigations      | Replay the two-reader timeline step by step, inspect heap fetches and maintenance counters, and run crash recovery on an isolated disposable cluster. Record predictions and observations in the casebook.                       |

Advanced studios use the same editor and casebook. Their field guides introduce related topics and offer further
experiments after the graded exercise.

The same learning loop runs across the campaign, internals investigations and advanced studios.

## Frontend development

Use Node.js 26 LTS and pnpm 12.21.0. Run `pnpm install --frozen-lockfile` and `pnpm dev` for the Vite development
server. It forwards API requests to the course service on port 8000. Run `pnpm build` to type-check the React frontend
and compile it into `dist/`. The Compose image performs this build automatically.
