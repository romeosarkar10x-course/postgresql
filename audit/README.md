# Course evidence audit

As of 2026-12-26 the course has **623 distinct objectives** in the [ID inventory](course.tsv). **No independent learner
passes were established.** The inventory includes subsequent scripted checks documented below. A scripted retest, a
difficulty label and a solved flag cannot establish who did the work or whether they used help.

| Evidence  | IDs | Observation                                                                                                                                                                                                                                    |
| --------- | --: | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| reference | 529 | [Smoke suite](../tests/smoke.ts) accepted 264 reports, 81 programs, 31 changes, 19 matching sets and 17 investigations. It also checked every option for 117 decisions without printing pass lines.                                            |
| reference |   1 | [Offline migration](../tests/migration.ts) verified `migrate-shop` on PostgreSQL 17 → 18, including a failed empty target, reset, larger fixture, evidence and cleanup. This is exercise 530.                                                  |
| scripted  |  10 | [Browser rehearsals](../tests/rehearsals.ts) verified guided and changed data runs, downloaded evidence and cleanup. The [manager](../lab-manager/checkpoints.ts) validates scenario output. Each ID doubles as its terminal command argument. |
| scripted  |   9 | Terminal drills exited successfully with default fixtures and the supplied till reference. Recovery used `market_closed`.                                                                                                                      |
| scripted  |   1 | [Package installation](../tests/packages.sh) verified package hashes, dependency recovery, alternative ordering and the running server after restart on both releases.                                                                         |
| scripted  |   1 | [Source builds](../tests/source-build.sh) checked both block sizes per release, rejected corrupt archives and mismatched builds, and verified durable rows after restart.                                                                      |
| scripted  |   1 | [Cluster initialization](../tests/initialize.sh) tested two settings profiles, a changed CSV layout, an alternative load and rejected submissions on both releases.                                                                            |
| scripted  |   1 | [Authentication](../tests/authentication.sh) tested peer, TLS, SCRAM, PAM, [GSSAPI](../tests/gss.sh) and [provider failures](../fieldwork/providers.md) on both releases plus [OAuth](../tests/oauth.sh) on 18.7.                              |
| scripted  |   1 | [Table kinds](../tests/tables.sh) verified session visibility, clean and immediate restarts, inherited and partitioned scans and foreign writes on both releases.                                                                              |
| scripted  |   1 | [SQL reference](../tests/reference.sh) checked results and SQLSTATEs for all 183 command IDs on both releases. Subscriptions stayed offline. The test label provider enforces no access policy.                                                |
| scripted  |   1 | [SQLite port](../tests/portability.sh) checked both releases, four minimal differences, ordered reports on two fixtures, alternate and rejected queries and cleanup.                                                                           |
| scripted  |   1 | [Index methods](../tests/indexes.sh) verified six methods, scan results, BRIN rechecks, key order, expressions, partial uniqueness, INCLUDE, heap fetches, size and insert WAL on both releases.                                               |
| scripted  |   1 | [Multilingual search](../tests/search.sh) checked English and Spanish stems, stop words, phrase scores, highlights, updates, trigram precision and both GIN indexes on both releases.                                                          |
| scripted  |   1 | [JSON storage](../tests/json.sh) checked JSON_TABLE, validation, nulls, line updates and equivalent path and containment queries against relational rows with both GIN classes on both releases.                                               |
| scripted  |   1 | [Turnstile capstone](../tests/capstone.sh) graded two workloads, an alternative deployment and eight failures on each release.                                                                                                                 |
| scripted  |   1 | [Incident Room](../tests/incidents.sh) checked twenty repairs, incomplete fixes and controls, masked loss, crash durability, replay, response files, prevention and blind assignment on both releases.                                         |
| scripted  |   1 | [Upstream review](../tests/upstream.sh) checked a synthetic failure and reapplied patch, TAP, boolean regression, isolation, translated help, color and rendered documentation links on both releases.                                         |
| scripted  |   1 | [Backend trace](../tests/internals.sh) checked bootstrap OIDs, planner estimates, a GDB return value and verifier results on clean and damaged backups on both releases.                                                                       |
| scripted  |   1 | [Scan callbacks](../tests/callbacks.sh) checked five scan interfaces, built-in controls and extension WAL replay across a checkpoint on both debug builds.                                                                                     |
| scripted  |   1 | [Server modules](../tests/modules.sh) checked language errors, worker exit, slot recovery and WAL retry on both releases and synthetic OAuth rejection on 18.                                                                                  |
| scripted  |   1 | [Parcel counter](../tests/pgxs.sh) tested PGXS builds, plans, privileges, SPI errors, version updates and dependent objects through removal on both releases.                                                                                  |
| scripted  |   1 | [Meter reports](../tests/series.sh) checked missed and overlapping runs, late readings, gaps, rotation, retention and restored Unicode, JSONB and search results on both releases.                                                             |
| scripted  |   1 | [Foreign receipts](../tests/fdw.sh) checked join placement, authentication, privileges, connection failures, snapshots, rollback and repair after a partial commit on both releases.                                                           |
| scripted  |   1 | [Spatial and vector](../tests/spatial.sh) checked SRIDs, geography distances, executed GiST and HNSW scans, exact neighbors and three rejected budgets on both releases.                                                                       |
| scripted  |   1 | [Bundled tools](../tests/bundled.sh) checked 51 modules on 17.12 and 53 on 18.7, plus both client programs on each, including disabled SELinux detection.                                                                                      |
| scripted  |   1 | [Managed incident](../tests/managed.sh) checked a restricted export, lost session, stale restore and replay decisions on both releases in an offline RDS simulation.                                                                           |
| scripted  |   1 | [Upgrade rehearsal](../tests/patch.sh) checked a real 17.11 to 17.12 patch and 17.12 to 18.7 upgrade, driver and planner changes, rejected writes and fallback on both paths.                                                                  |
| scripted  |   1 | [Live cutover](../tests/cutover.sh) checked two return paths and a refused redirect under traffic for offline restore, physical moves on both pins, logical replication and pg_upgrade.                                                        |
| scripted  |   1 | [Patroni](../tests/patroni.sh) checked leader, minority and quorum loss separately, writer probes, elapsed time, retries, streaming rejoin and receipts on both releases.                                                                      |
| scripted  |   1 | [Fencing](../tests/fence.sh) checked a TCP partition, promotion after shutdown, timeline history, rewind, full reseed and ledger reconciliation on both releases.                                                                              |
| scripted  |   1 | [Change data capture](../tests/cdc.sh) checked interrupted apply, duplicate commits, filtered copy, partition routing, schema and conflict recovery, and sequence repair on both releases.                                                     |
| scripted  |   1 | [Replication slots](../tests/slots.sh) checked retention, disk forecasts, alerts, invalidation and rebuilt consumers on both releases.                                                                                                         |
| scripted  |   1 | [Replication](../tests/quorum.sh) checked commit waits, cascading reads, feedback, cancellations and surviving sales on both releases.                                                                                                         |
| scripted  |   1 | [Physical integrity](../tests/integrity.sh) checked separate index and heap damage, three diagnostics, alternative and rejected repair decisions and all receipts on both releases.                                                            |
| scripted  |   1 | [Point-in-time recovery](../tests/pitr.sh) checked five incidents, standby replay, sales after recovery, both objectives and alternative and rejected repairs on both releases.                                                                |
| scripted  |   1 | [Incremental backups](../tests/incremental.sh) checked both releases, summary ranges, two increments, four restores, retention alerts, an alternative policy and rejected policies.                                                            |
| scripted  |   1 | [Full volumes](../tests/quota.sh) checked four isolated failures, tablespace relocation, logging, alert delivery and recovery after monitor and database restarts on both releases.                                                            |
| scripted  |   1 | [Routine maintenance](../tests/maintenance.sh) checked autovacuum tuning, a pinned horizon, age warnings, freeze progress and lock and space comparisons on both releases.                                                                     |
| scripted  |   1 | [Streaming reads](../tests/stream.sh) checked snapshot release, standby routing, COPY backpressure, client memory and a full retry after disconnect on both releases.                                                                          |
| scripted  |   1 | [Outbox](../tests/outbox.sh) checked publisher and consumer crashes, competing claims, lease expiry, stale workers, poison messages, deduplication and recovered job states on both releases.                                                  |
| scripted  |   1 | [Booking replay](../tests/replay.sh) checked a lost COMMIT reply, immutable receipts, constraint rollback, retry limits, jitter and recovered stock on both releases.                                                                          |
| scripted  |   1 | [Pooling](../tests/pooling.sh) checked tenant isolation, backend reuse, session state and transaction boundaries with direct connections and PgBouncer on both releases.                                                                       |
| scripted  |   1 | [Node service](../tests/service.sh) checked exact HTTP round trips, transaction affinity, query budgets, leaks, timeout recovery and reserved admin access on both releases.                                                                   |
| scripted  |   1 | [Client protocol](../tests/libpq.sh) checked traced queries, cancellation, pipeline rollback, COPY, ECPG and large-object cleanup on both releases.                                                                                            |
| scripted  |   1 | [Resource budgets](../tests/budget.sh) checked repeat limits, lost writes, peak memory, connections, spills, bloat and concurrent vacuum on both releases.                                                                                     |
| scripted  |   1 | [Planner experiments](../tests/planner.sh) checked executed plans, results and reversals under ten controlled changes on both releases.                                                                                                        |
| scripted  |   1 | [Diagnosis](../tests/diagnose.sh) checked CPU, disk and lock evidence and equal warm replays of a repaired lookup on both releases.                                                                                                            |
| scripted  |   1 | [Load sweeps](../tests/load.sh) checked both releases at six client counts, two skew levels, repeated cold and warm runs, committed totals, percentiles, failures, retries and saturation.                                                     |
| scripted  |   1 | [Crash recovery](../tests/wal.sh) verified eviction, dirty pages, checkpoint positions, WAL images in both tools and recovered rows on both releases.                                                                                          |
| scripted  |   1 | [B-tree pages](../tests/btree.sh) checked leaf splits, fillfactor, height, posting lists, heap references, logical rows and amcheck before and after churn on both releases.                                                                   |
| scripted  |   1 | [Heap versions](../tests/heap.sh) checked retained snapshots, rollback, HOT and indexed changes, pruning, freezing and index-only heap fetches on both releases.                                                                               |
| scripted  |   1 | [Storage](../tests/storage.sh) verified tablespace paths, segments, forks and TOAST measurements through update and vacuum on both releases.                                                                                                   |
| scripted  |   1 | [Server processes](../tests/processes.sh) verified query stages, workers and waits, OS samples, maintenance logs and live rosters on both releases.                                                                                            |
| scripted  |   1 | [Procedural languages](../tests/languages.sh) checked stored charges, errors, creation and execution rights and file access on two isolated builds.                                                                                            |
| scripted  |   1 | [Dispatch alerts](../tests/triggers.sh) checked rewrite plans, trigger order, recursion, transition tables, deferred and DDL records and notification delivery on both releases.                                                               |
| scripted  |   1 | [Dispatch routines](../tests/routines.sh) checked role grants, snapshots, parallel plans, cursor batches, error diagnostics and committed receipts on both releases.                                                                           |
| scripted  |   1 | [Dispatch locks](../tests/locks.sh) verified queue and cycle edges, cancellation, timeouts, victim retry and prepared work after restart in two databases on both releases.                                                                    |
| scripted  |   1 | [Transaction isolation](../tests/isolation.sh) checked snapshots, lost updates, write skew, predicate locks, SQLSTATE and committed balances after retries on both releases.                                                                   |
| scripted  |   1 | [Schema reconstruction](../tests/schema.sh) checked two logins, role-specific metadata, rebuilt tables, defaults, local foreign keys and rejected scripts on both releases.                                                                    |
| scripted  |   1 | [Text and time zones](../tests/locale.sh) checked client bytes, normalization, folding, sorting, versions, index migration, collisions, session zones and daylight-saving round trips on both releases.                                        |
| scripted  |   1 | [Function boundaries](../tests/functions.sh) verified values, types and SQLSTATEs for sections 9.1–9.31 and type resolution, plus accepted and rejected packing views on both releases.                                                        |
| scripted  |   1 | [Type boundaries](../tests/types.sh) verified results and SQLSTATEs across Chapter 8 type families and transaction snapshots, plus accepted and rejected settlement views on both releases.                                                    |
| scripted  |   1 | [Views](../tests/views.sh) verified nested check options, stale and refreshed rows with a concurrent reader and reversible dependency cascades on both releases.                                                                               |
| scripted  |   1 | [Partitions](../tests/partitions.sh) tested default conflicts, row preservation, attachment, detachment, range, list and hash routing and actual scans with and without pruning on both releases.                                              |
| scripted  |   1 | [Order modeling](../tests/orders.sh) tested both receipt policies, a reversible cascade, competing prices and refunds, alternative solutions and rejection of an unlocked refund function on both releases.                                    |
| scripted  |   1 | [Five roles](../tests/roles.sh) checked grants, inheritance, path shadowing, tenant isolation and bound values in server logs on both releases.                                                                                                |
| scripted  |   1 | [Settings](../tests/settings.sh) checked precedence, rejected edits, reloads, restarts and restoration on both releases.                                                                                                                       |
| scripted  |   1 | [psql](../tests/psql.sh) checked help, interpolation, error handling, atomicity and exact reports on both releases.                                                                                                                            |
| scripted  |   1 | [Utilities](../tests/utilities.sh) checked successful and rejected uses for the other 34 Part VI programs against both manuals on two fixtures per release.                                                                                    |
| scripted  |   6 | [Project probes](../tests/project-probes.ts) exercised [first and retest assertions](../fieldwork/projects/assess.sh) after the baseline. No learner submissions or reviewer records assessed.                                                 |
| scripted  |   3 | [Executor walkthrough](../tests/executor.sh) checked GDB stacks, counters and plans before and after indexing on both pins. It accepted equivalent predictions and rejected three mistakes.                                                    |

## Where to strengthen existing checks

Filter `course.tsv` by `next_review` before adding exercises. The recommendation identifies one immediate gap per ID.
The runner and check source are paths from the repository root. Program rows list the individual probe labels run by
[gradeProgram](../server/programs.ts). The [course loader](../server/course.ts) supplies the task or matching prompts.

- **264 reports** now have [paired SQL probes](../tests/report-probes.ts). For each ID the smoke suite substitutes a
  different expression or query into the reference and submits it through the app. It must match on both fixtures. A
  second substitution must fail on row values, multiplicity or order. A query error, a column mismatch or a missing plan
  fails the test. These are scripted variants of the reference. Review independent solutions on fresh data next.
- **31 changes** now have [paired SQL probes](../tests/change-probes.ts). Each mistake must trigger the expected stock,
  staging, returned row or constraint feedback. The [change grader](../server/changes.ts) now includes tied debts, tied
  latest quantities, staged zero balances, negative deliveries to existing bins and an older reading larger than the
  latest import. For `replay-credit`, check both the first run and the replay so two half credits cannot pass. Review
  independent solutions on fresh data next.
- **81 programs** now have [paired SQL probes](../tests/program-probes.ts). Each alternative must pass in a fresh
  database. Each mistake must produce the exact expected check, notification mismatch or verifier exception. Two
  mistakes initially passed. [East policy](../content/programs/east-policy.json5) now tries a direct west insert because
  a policy can reject reassignment while allowing that insert.
  [Manifest quarantine](../content/programs/quarantine-manifest.json5) clears the rejection log before replay so a
  duplicate log entry cannot mask a swallowed duplicate in the accepted rows. Review independent solutions on fresh data
  next.
- **17 investigations** now have [paired runs](../tests/investigation-probes.ts) on reset fixtures. The smoke suite
  submits a valid variation, a wrong outcome with the correct conclusion and the walkthrough. The second run must fail
  on the measured outcome. [Observation checks](../server/observations.ts) compare plan output, affected rows, session
  states or sampled results. [Two counts](../server/grading.ts) also compares six ordered counts with the learner's
  report. Reset keeps the history and starts fresh evidence for grading. Review the full experiment and explanation.
  Samples retain up to four result rows and checks cover specific observations only. Equal plan cardinalities cannot
  establish equal values, and HOT counters can lag. Inspect the full plans, policy behavior, choice of controls and
  reasoning independently.
- **117 decisions and 19 matching sets** check recognition. The [record tests](../tests/attempt.test.ts) cover all
  fixtures. [Browser checks](../tests/browser.spec.ts) exercise a mistaken explanation, alternative reasoning,
  assistance, retry and export for one of each. Review [conceptual reasoning](../README.md#review-conceptual-reasoning)
  on a changed case separately.
- **Projects and fieldwork** need retained independent attempts and review. For example, `incident` checks restored
  output but prints plans without proving a performance improvement. Collect the plans and review the diagnosis.

## Project checks added after the baseline

Run `node tests/project-probes.ts` from the repository root with Docker. Each of the 54 runs uses its own
network-disabled PostgreSQL 17 container (17.12 in this audit). The suite invokes the grader directly, bypassing the
learner submission log. Each round must accept two solutions, reject a specific mistake with the expected feedback and
accept the reference again after cleanup. The runner checks container removal after every attempt. Three extra mistakes
must pass the first workload and fail the changed workload.

| Commission | Rejected in both rounds                      | Rejected only on retest                       |
| ---------- | -------------------------------------------- | --------------------------------------------- |
| bank       | Store a hash in place of the supplied token  |                                               |
| tickets    | Replace an unexpired hold on the next minute | Keep the previous buyer at exact expiry       |
| analytics  | Sum only the current day                     | Count six previous rows across a calendar gap |
| tenants    | Audit the privileged function owner          |                                               |
| events     | Shift event dates by one day                 | Delete the cutoff day                         |
| incident   | Mark all busy-lane work complete             |                                               |

The bank and event graders now compare exact postings and ingested rows. Totals alone allowed changed tokens and dates.
The ticket retest now compares both seats and buyers after the second reservation. See the
[review sheet](../fieldwork/projects/README.md#review-sheet) for evidence still needed from a learner.

## Report fixture checks added after the baseline

Seven mistakes initially passed both fixtures. The hidden [market](../db/hidden.sql),
[ticketing](../db/ticketing/hidden.sql) and [transfer](../db/transfer/hidden.sql) data now distinguish them.

| Report            | Mistake the hidden data exposes                                                    |
| ----------------- | ---------------------------------------------------------------------------------- |
| `routing-parity`  | Include a guest at stall 1 when exactly one routing rule should apply.             |
| `buyer-history`   | Treat a cheaper receipt with a later ID at the same timestamp as a prior purchase. |
| `paired-vouchers` | Compare payments with unit prices instead of extended line values.                 |
| `held-premium`    | Compare a held seat with the cheapest sold seat instead of the most expensive.     |
| `berth-gaps`      | Merge disjoint bookings into a single span and lose an internal opening.           |
| `ticket-cashback` | Allocate leftover points by whole shares instead of fractional remainders.         |
| `school-quota`    | Let an unscored applicant consume a place ahead of a scored applicant.             |

## Section 1 review queue

The `next_review` column groups the 623 objectives by the evidence still needed. Use the
[ledger review rules](../manual/LEDGER.md#review-an-entry) for each release. Keep a learner's prediction, fixture or
seed, commands, before and after observations, explanation and cleanup together. Record which hints were available.

|                                  IDs | What to check on a fresh attempt                                                                                                                                     |
| -----------------------------------: | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
|    376 reports, changes and programs | Replay the learner's own SQL on changed data. Compare the returned rows or durable changes and inspect side effects.                                                 |
|                    17 investigations | Review the full experiment and explanation beyond the sampled output.                                                                                                |
|   117 decisions and 19 matching sets | Ask for reasoning on a new case. The smoke suite checks feedback for the supplied choices.                                                                           |
|                          1 migration | Review the cutover decision, rollback plan and downloaded evidence from the independent retest.                                                                      |
| 10 rehearsals and 74 terminal drills | Withhold the guide. Ask the learner to predict, diagnose and justify the response using the actual logs. Changing row counts alone still runs the supplied solution. |
|        6 projects and 3 source stops | Collect both project submissions and review sheets, or inspect debugger traces, counters and a regression check.                                                     |

The [browser migration test](../tests/migration.sh) forces a one-second comparison timeout and verifies cleanup. It
kills the manager during an active migration, checks startup removal of the shop and private network, then runs the ten
rehearsals and the migration with the normal deadline. It also covers idle expiry and graceful shutdown. Only the opt-in
manager mounts the host Docker socket.

Use the [journal](../README.md#save-a-fieldwork-attempt) alongside the downloads. For each rehearsal the browser suite
accepts both the complete transcript and a shorter selection of relevant observations. It changes one observation while
retaining other success messages and also substitutes a different fixture size. Both must fail. These are evidence
checks on fixed scripts. They leave the learner's choice of remedy and explanation for review. For the shop, the suite
also restores with `-1`, rejects an archive listing alone and tests two disposable target faults outside the console. An
unlogged line table fails the catalog check. A rule that silently drops new lines fails a client checkout even with
every original row intact. Removing the faults must restore a passing result.

Run `sh tests/stack.sh` to inspect both pinned database containers and their separate internal networks. A disposable
Compose project checks password rotation, grading after restart, removal of a temporary database and persistence of
course and progress markers across a full stop and restart. The [course database](../compose.yaml) keeps its existing
local login and persistent volume. Keep destructive exercises in the disposable labs.

## Reproduce from the repository root

Use the project's Node.js 26 LTS environment. Run `node tests/course-audit.ts` to regenerate the TSV and `pnpm test` to
check freshness, IDs, paths and script coverage. Generation reads local content and static mappings only. It does not
execute labs or certify a new baseline. Run `./tests/verify.sh both` to exercise all four probe sets against PostgreSQL
17.12 and 18.7. Omit `both` for 17.12 or use `18` for 18.7 alone. The smoke runner checks 529 app exercises, including
decision and matching feedback. It checks that the live lab is unavailable without the lab manager. It does not run the
migration, rehearsals, projects, terminal scripts or source tours.

The baseline also passed 18 unit tests, 16 browser tests, lint and build. Rerun with `pnpm test`, `pnpm test:browser`,
`pnpm lint`, `pnpm build`, `./tests/verify.sh` and `./tests/migration.sh`. The last two require Docker. The migration
suite uses the opt-in lab manager with Docker socket access and accepts a Chromium executable via `CHROMIUM`.

Run `sh tests/single.sh` after
[caching PostgreSQL 17.12](../fieldwork/operations.md#disposable-postgresql-17-terminal-labs). This checks the
[shared terminal runner](../fieldwork/single.sh) for resource limits, isolation, interruption, timeout, cleanup and
repeatability. The project probes use the same runner. These checks exercise infrastructure and leave the course
evidence levels unchanged.

Run `sh tests/pair.sh` after [caching both images](../fieldwork/operations.md#two-server-terminal-labs). This checks
isolation, limits, interruption, timeout and cleanup for the [two-server worker](../fieldwork/pair.sh) under `run.sh`.
It runs `move`, `transfer`, `physical`, `logical` and `upgrade` twice each with different row counts.

Run `sh tests/backups.sh` with both images cached. The
[backup rehearsal](../fieldwork/operations.md#losing-the-order-server) checks encrypted WAL and dump restores,
retention, independent key recovery, row digests and measured budgets. It also tests delayed failure, an unrelated key,
a changed timestamp and a missing bundle on each release.

With the [Node service prerequisites](../fieldwork/service.md) and both images cached, run `sh tests/capstone.sh`.
Verify the [turnstile rollout](../fieldwork/capstone.md) on fresh clusters with seeds 271 and 899 (11 and 24 ms pacing)
and an alternative deployment on each pin. Reject slow lookup, incompatible migration, failed recovery, failed rollback,
excessive grants, missing validation, lost receipts and altered mobile rows. The replay tests also change recovered
rows, acknowledgments and timing evidence. Reserve the rubric and blind repeat for human assessment.

With both images cached, run `sh tests/incidents.sh` to verify the [Incident Room](../fieldwork/incidents.md). Pass a
decimal seed to run its repair, incomplete fix and clean control on both releases alongside the loss and response
checks. For a fault-free dashboard and grade use `./fieldwork/run.sh incidents 18.7 35824 --control`. Keep these checks
outside the blind attempt.

With both images cached, run `sh tests/pgxs.sh ARCHIVE_DIRECTORY` and [server modules](../fieldwork/modules.md) with
`sh tests/modules.sh ARCHIVE_DIRECTORY` using the [parcel counter sources](../fieldwork/pgxs.md). Omit the directory to
reuse both debug builds. Run `sh tests/callbacks.sh` with the same builds for
[scan callbacks and recovery](../fieldwork/callbacks.md). With GDB and local child tracing enabled, run
`sh tests/internals.sh` for the [backend trace](../fieldwork/internals.md) and `sh tests/executor.sh` for the
[executor tour](../fieldwork/executor.md#trace-the-executor). With both debug builds, source archives, gettext and
DocBook tools, run `sh tests/upstream.sh ARCHIVE_DIRECTORY` for the [upstream review](../fieldwork/upstream.md).

Cache both images and the [pg_cron packages](../fieldwork/series.md). Run `sh tests/series.sh` to compare refresh
policies and check hourly totals and archived readings on both releases.

With both images cached, run `sh tests/fdw.sh` for the [foreign receipt lab](../fieldwork/fdw.md). Compare executed
plans and check durable receipts after a failed commit, restart and repeated repair.

Cache both images and the [spatial packages](../fieldwork/spatial.md). Run `sh tests/spatial.sh` to check the delivery
radius, exact and approximate searches, two accepted efforts and separate recall, latency and storage failures.

With both images cached, run `sh tests/bundled.sh` for [Appendices F and G](../fieldwork/bundled.md). Compare the
results with each manual, including the four SPI examples. External package support is a documentation review.

With both images cached, run `sh tests/managed.sh` for [the simulated RDS incident](../fieldwork/managed.md) and verify
both the reconciled recovery and the blocked replay on each release.

Follow the [upgrade rehearsal setup](../fieldwork/patch.md) for Node, both images and the cached 17.11 package. Run
`sh tests/patch.sh` for both upgrades, the denied reservations, corrupt archive rejection and timeout cleanup.

Cache both PostgreSQL images as in the [cutover lab](../fieldwork/cutover.md). Run `sh tests/cutover.sh` for the
deadline, cleanup, forward switch and rollback checks.

Cache the packages in the [Patroni lab](../fieldwork/patroni.md) and both PostgreSQL images. Run `sh tests/patroni.sh`
for three fresh incidents on each release. Compare the route and direct writer probes during a leader crash, loss of one
voter and loss of two. Check retries, elapsed time, replica streaming and the final ledger.

Run `sh tests/fence.sh` with both images cached for the [fencing lab](../fieldwork/fence.md). Verify rejected and
alternative decisions, the fork position, both rejoin paths, write probes and repeated ledger retries.

Run `sh tests/cdc.sh` with both images cached for the [CDC lab](../fieldwork/cdc.md). Check the alternative and rejected
offset decisions, both restarts, per-release errors, exact subscriber rows and the next sequence value.

Run `sh tests/slots.sh` with both images cached for the [slot lab](../fieldwork/slots.md). Verify the disk forecast,
alternative and rejected alerts, a rebuilt standby and the exact events missing from a new logical stream.

Run `sh tests/quorum.sh` with both images cached for the [replication lab](../fieldwork/quorum.md). Check both routes
through the cascade, the primary fallback, alternative and rejected functions, repeated recovery, timeout and
interruption cleanup.

Run `sh tests/integrity.sh` with both images cached for the [physical integrity lab](../fieldwork/integrity.md). Compare
both damaged copies, reject the wrong repair and verify clean checksums, structures and exact amounts.

Run `sh tests/pitr.sh` with both images cached for the [point-in-time lab](../fieldwork/pitr.md). Verify the named
stops, selective repairs and recovery budgets. Reject unsafe repairs before applying them.

Run `sh tests/incremental.sh` with both images cached for the [incremental backup lab](../fieldwork/incremental.md).
Check the newest recoverable endpoint on fresh copies and reject policies that lose dependencies or block safe expiry.

Run `sh tests/staged.sh` with the same cached images. The terminal `backups` and `compare` commands share
[offline limits](../fieldwork/offline.sh) with the single-container runner. The test interrupts each command, triggers a
one-second timeout and checks for leftover containers, volumes and networks after each run. It verifies both recovery
paths and the upgrade rollback with 7,500 and 12,345 rows. The browser manager launches its own containers. Its guided
and changed-data tests cover the shared scripts but do not establish terminal resource limits.

Cache the [Debian packages](../fieldwork/operations.md#install-postgresql-packages) and run
`sh tests/packages.sh "$packages"` for both releases.

Follow the [build setup](../fieldwork/operations.md#build-postgresql-from-source) and run
`sh tests/source-build.sh /tmp/course-manual` for both source archives.

Follow the [SQL reference setup](../fieldwork/reference.md#prepare-once) to cache the images and build the test provider
with `build-seclabel.sh`, a helper for `reference`. Run `sh tests/reference.sh` for the command cases. Run
`sh tests/tables.sh` for [table kinds](../fieldwork/tables.md), `sh tests/partitions.sh` for
[partitioning](../fieldwork/partitions.md), `sh tests/views.sh` for [views](../fieldwork/views.md), `sh tests/types.sh`
for [type boundaries](../fieldwork/types.md), `sh tests/functions.sh` for
[function boundaries](../fieldwork/functions.md), `sh tests/schema.sh` for
[schema reconstruction](../fieldwork/schema.md), `sh tests/indexes.sh` for [index methods](../fieldwork/indexes.md),
`sh tests/json.sh` for [JSON storage](../fieldwork/json.md), `sh tests/search.sh` for
[multilingual search](../fieldwork/search.md), `sh tests/portability.sh` for the
[SQLite port](../fieldwork/portability.md) with Python 3.11+ and SQLite 3.31+, `sh tests/locale.sh` for
[text and time zones](../fieldwork/locale.md) and `sh tests/orders.sh` for [order modeling](../fieldwork/orders.md) with
both pinned images cached. Run `sh tests/isolation.sh` for [transaction isolation](../fieldwork/isolation.md) and
`sh tests/locks.sh` for [dispatch locks](../fieldwork/locks.md). Run `sh tests/routines.sh` for
[dispatch routines](../fieldwork/routines.md). Run `sh tests/triggers.sh` for
[dispatch alerts](../fieldwork/triggers.md). Follow the [language setup](../fieldwork/languages.md#prepare-once) and run
`sh tests/languages.sh "$archives"`. The `build-languages.sh` helper belongs to `languages`. Run `sh tests/processes.sh`
for the [live query trace](../fieldwork/executor.md#follow-a-live-query). Run `sh tests/storage.sh` for
[relation files and TOAST](../fieldwork/storage.md), `sh tests/heap.sh` for [heap versions](../fieldwork/heap.md) and
`sh tests/btree.sh` for [B-tree pages](../fieldwork/btree.md). Run `sh tests/wal.sh` for
[crash recovery](../fieldwork/wal.md), `sh tests/load.sh` for [load sweeps](../fieldwork/load.md), `sh tests/planner.sh`
for [plan selection](../fieldwork/planner.md), `sh tests/budget.sh` for [resource budgets](../fieldwork/budget.md) and
`sh tests/diagnose.sh` for [diagnosis](../fieldwork/diagnose.md) on a disk-backed checkout with direct I/O. Run
`sh tests/stream.sh` for [streaming reads](../fieldwork/stream.md) and `sh tests/rollout.sh` for
[application migration](../fieldwork/operations.md#application-migrations) with both images cached. The rollout check
extends the browser rehearsal with concurrent rollback and a rejected unit error on both releases. Run
`sh tests/maintenance.sh` for [routine maintenance](../fieldwork/maintenance.md) and `sh tests/quota.sh` for
[full volumes](../fieldwork/quota.md) with the same images. Run `sh tests/libpq.sh ARCHIVE_DIRECTORY` to build and check
the [client lab](../fieldwork/libpq.md) on both releases. Omit the directory to reuse built clients. Follow the
[Node service setup](../fieldwork/service.md) and run `sh tests/service.sh`, `sh tests/replay.sh` for
[booking replay](../fieldwork/replay.md) and `sh tests/outbox.sh` for [outbox delivery](../fieldwork/outbox.md). Cache
the [pooling packages](../fieldwork/pooling.md) and run `sh tests/pooling.sh`. Run `sh tests/authentication.sh` for
[local authentication](../fieldwork/operations.md#authenticate-local-clients). Cache the
[Kerberos packages](../fieldwork/gss.md#prepare-the-private-realm) and run `sh tests/gss.sh`. For
[OAuth](../fieldwork/providers.md#trace-an-oauth-grant) on 18.7, run `sh tests/oauth.sh ARCHIVE_DIRECTORY` with Node 26
or omit the directory with both debug builds cached. Run `sh tests/roles.sh` for
[role separation](../fieldwork/operations.md#separate-five-roles), `sh tests/initialize.sh` for
[cluster initialization](../fieldwork/operations.md#initialize-a-cluster) and `sh tests/settings.sh` for
[configuration precedence](../fieldwork/operations.md#trace-settings-across-a-restart). Run `sh tests/psql.sh` for
[psql scripting](../fieldwork/operations.md#script-a-transfer-with-psql). Follow the
[utility setup](../fieldwork/utilities.md#prepare-once) and run `sh tests/utilities.sh` for the remaining Part VI
programs. The `build-ecpg.sh` helper belongs to `utilities`. For the other terminal-only rows run
`./fieldwork/run.sh ID` for `operations`, `contention`, `backfill`, `rescue`, `move` and `transfer`. Run
`./fieldwork/run.sh programs fieldwork/programs/reference.sql` for the combined till checks. Run
`docker compose --env-file /dev/null -p ledger-audit run --rm -T ID` for `benchmark` and `recovery`, or use
`./fieldwork/run.sh ID`. The shared cluster setup, backup stage, selective restore and fallback scripts belong to their
calling drills (`cluster.sh` is shared, `backup-stage.sh` belongs to `backups`, `selective.sh` to `move`, and
`fallback.sh` to `transfer`).
