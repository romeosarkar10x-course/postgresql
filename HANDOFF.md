# PostgreSQL roadmap handoff

As of 2026-12-26 the [roadmap](TODO.md) has 70 of 71 engineering tasks complete, 1 remaining, 623 objectives and 530
exercises. No learner reviews or independent passes have been recorded. Defer learner assessment until course
development is complete.

## Finish evidence checks

1. Continue §1 by strengthening specific practical checks and auditing coverage across projects and terminal drills.
   Keep learner assessment deferred.
2. Regenerate with `node tests/course-audit.ts` and follow the [ledger checks](manual/LEDGER.md). Verify counts before
   updating documentation. Run `pnpm test`, `pnpm lint`, `pnpm format:check` and `pnpm build`. See the
   [reproduction guide](audit/README.md#reproduce-from-the-repository-root).

## Last verified work

The [browser labs](README.md#browser-migration-lab) continue §1. Run `./tests/migration.sh` with the Docker socket,
cached images and Playwright Chromium (or set `CHROMIUM`). Check guided and atomic restores, logged tables and client
checkout on the 17.12 to 18.7 move. For ten fixed rehearsals, verify downloaded transcripts, shorter selections,
incorrect observations and fixture mismatches in both modes. Review the journal, cutover and diagnosis separately.

The [executor tours](fieldwork/executor.md#trace-the-executor) continue §1. With both debug builds cached and GDB child
tracing allowed, run `sh tests/executor.sh`. Both pins checked live call counts, stacks and plans across changed limits,
offsets and indexed retries. Review the learner’s own predictions and explanations separately.

The [offline journal](README.md#save-a-fieldwork-attempt) continues §1 for the other 94 objectives. Run
`node --test tests/fieldwork-attempt.test.ts tests/attempt.test.ts`. The CLI checks include all five kinds, rejected
records and a fresh repeat. Review referenced evidence separately. The journal does not grade the underlying tasks.

The [concept record](README.md#save-a-decision-or-matching-attempt) continues §1. Run
`node --test tests/attempt.test.ts` and
`pnpm test:browser --grep 'record recognition|schema decision|matching saves|attempt export'` with a disposable course
database and a built app. On 17.12 and 18.7 the five browser checks covered decisions, matching, retries and exports
including a SQL control. Leave explanations and changed cases to reviewers.

The [OAuth exercise](fieldwork/providers.md#trace-an-oauth-grant) finishes §2 on Linux. Run `sh tests/oauth.sh` with
both debug builds cached and Node 26. On 18.7 both fixtures checked HTTPS client credentials, a mapped identity,
audience and scope denials, cached login after issuer loss and rejection during registry loss. SSPI and BSD
authentication remain optional reading.

The [GSSAPI exercise](fieldwork/gss.md) continues §2. Run `sh tests/gss.sh` with both images and the packages in `.gss`
cached. Both releases checked mapped and denied logins, a cached service ticket after KDC shutdown and failed requests
with a TGT alone and an empty cache.

The [PAM exercise](fieldwork/providers.md#trace-a-pam-login) continues §2. Run `sh tests/authentication.sh` with both
images cached. Compare a successful login, password and account denials, credential store loss and a separate SCRAM
control for each fixture on 17.12 and 18.7.

The [coverage report](manual/LEDGER.md#coverage-and-gaps-by-major) finishes §15. Run `python3 manual/ledger.py check`
and export unresolved entries with `python3 manual/ledger.py gaps VERSION` for 17.12 and 18.7. Review exclusions
separately and keep the capstone decision outside the manual totals.

The [turnstile capstone](fieldwork/capstone.md) continues §15. Run `sh tests/capstone.sh` with the Node service
prerequisites. Check both workloads, the alternative and eight rejected changes on both pins. The grader reconciles the
client ledger after crash recovery, checks service targets and probes grants, constraints and both clients. Leave blind
repeats and the rubric to human reviewers. No independent pass follows from the scripted checks.

The [Incident Room](fieldwork/incidents.md) finishes §14. With both images cached run `sh tests/incidents.sh`. Both pins
checked twenty repairs, incomplete fixes and controls. The replay caught masked loss before debrief and the crash check
rejected unlogged orders. Pass a seed to validate an assigned shift. The submission checks cover response sections, a
false → true prevention query and fresh blind assignments. Leave judgment to the human rubric.

The [upstream review](fieldwork/upstream.md) finishes §13. With debug builds, gettext, DocBook tools and both source
archives, run `sh tests/upstream.sh ARCHIVE_DIRECTORY`. Both pins caught the synthetic pg_config regression and passed
the reapplied patch, TAP, boolean regression, deadlock isolation, translation, documentation and color checks.

The [backend trace](fieldwork/internals.md) continues §13. Run `sh tests/internals.sh` with both debug builds cached and
GDB child tracing allowed. Both versions matched the bootstrap IDs, frequency estimates and GDB return value. The
independent decoder and pg_verifybackup agreed on a clean backup and the damaged heap.

The [scan callbacks](fieldwork/callbacks.md) continue §13. Run `sh tests/callbacks.sh ARCHIVE_DIRECTORY` or omit the
directory with both debug builds cached. Both releases passed the five scan checks and replayed only the marker flushed
after the checkpoint. Match its LSN to the recovery log.

The [server modules](fieldwork/modules.md) continue §13. Run `sh tests/modules.sh ARCHIVE_DIRECTORY` or omit the
directory with both debug builds cached. Both releases passed handler, worker, decoding, archive and shutdown checks. On
18 the private OAuth fixture rejected a denied token and an identity mismatch before accepting the courier.

The [parcel counter](fieldwork/pgxs.md) starts §13. Run `sh tests/pgxs.sh ARCHIVE_DIRECTORY` or omit the directory to
reuse the assertion builds under `.debug/RELEASE/opt/course`. Both releases passed the PGXS regression. Compare plans,
SPI error recovery, privileges and totals across upgrade, blocked removal, conversion and fresh installation.

The [time series lab](fieldwork/series.md) finishes §12. With both images and the packages in `.series` cached, run
`sh tests/series.sh`. Both releases passed the pg_cron and external scheduler checks. Compare missed runs, overlap, late
readings and hourly reports, then verify Unicode, JSONB and search results after retiring and restoring a day.

The [foreign receipt lab](fieldwork/fdw.md) continues §12. With both images cached, run `sh tests/fdw.sh`. Both pins
passed the join, credentials, snapshot, rollback and connection failure checks. Inspect the partial commit after restart
and verify two repairs against both depots and the local journal.

The [spatial lab](fieldwork/spatial.md) continues §12. With both images and the packages in `.spatial` cached, run
`sh tests/spatial.sh`. Both pins passed the delivery radius and executed index checks. Compare exact and HNSW results
and reject low recall, a missed latency target and an oversized index separately.

The [bundled inventory](fieldwork/bundled.md) starts §12. With both images cached, run `sh tests/bundled.sh`. Both
releases passed installation, permissions, use, failure and removal checks. The container checks disabled SELinux only.
External extensions have separate version notes.

The [managed incident](fieldwork/managed.md) finishes §11. With both images cached, run `sh tests/managed.sh`. Check a
live export and session loss in an offline RDS simulation. Verify reconnect, authorized replay and escalation when
replay is withheld on both pins.

The [upgrade rehearsal](fieldwork/patch.md) continues §11. With the cached 17.11 package, both images and Node, run
`sh tests/patch.sh`. Compare a minor restart and a 17 → 18 copy upgrade on restored clusters. Verify plan and driver
changes, generated totals and fallback after a denied reservation.

The [cutover lab](fieldwork/cutover.md) starts §11. Run `sh tests/cutover.sh` with both images cached. Compare offline
restore, physical cutover on each pin, logical replication and pg_upgrade. Measure both pauses, reject a stale redirect
and verify each rollback against receipts after writes resume.

The [Patroni lab](fieldwork/patroni.md) finishes §10. Cache the Debian packages and both images, then run
`sh tests/patroni.sh`. Compare a leader crash and loss of one or two etcd voters with manual fencing. Check routing,
elapsed time, client retries and both copies after rejoin.

The [fencing lab](fieldwork/fence.md) continues §10. Run `sh tests/fence.sh` with both images cached. All 16 scenarios
passed across 17.12 and 18.7. Cut replication, fence the old writer, check the timeline fork and reconcile both copies
with the client ledger after rewind or a full reseed.

The [CDC lab](fieldwork/cdc.md) continues §10. Run `sh tests/cdc.sh` with both images cached. All 16 scenarios passed
across 17.12 and 18.7. Reconcile interrupted and duplicate credits, check filtered partition routing and repair schema
drift, conflicting writes and sequence state before verifying the subscriber.

The [slot lab](fieldwork/slots.md) continues §10. Run `sh tests/slots.sh` with both images cached. All 14 scenarios
passed across 17.12 and 18.7. Check retention and catalog horizons, forecast disk exhaustion, trigger checkpoint
invalidation and reconcile a reseeded standby and a logical stream missing two events.

The [replication lab](fieldwork/quorum.md) starts §10. Run `sh tests/quorum.sh` with both images cached. All 16
scenarios passed across 17.12 and 18.7. Time commits, compare priority and quorum waits, check cascading read routes,
measure retained tuples under feedback and reconcile acknowledged sales after promotion.

The [physical integrity lab](fieldwork/integrity.md) finishes §9. Run `sh tests/integrity.sh` with both images cached.
All 12 scenarios passed across 17.12 and 18.7. Compare offline checksums, amcheck and pg_amcheck on separate damaged
copies, choose an index rebuild or a cold restore and verify all receipts and structures.

The [point-in-time lab](fieldwork/pitr.md) continues §9. Run `sh tests/pitr.sh` with both images cached. All 20
scenarios passed across 17.12 and 18.7. Recover five destructive changes separately, verify replay of the deletion,
preserve later sales and compare loss and elapsed time against both objectives.

The [incremental backup lab](fieldwork/incremental.md) continues §9. Run `sh tests/incremental.sh` with both images
cached. All 16 scenarios passed across 17.12 and 18.7. Protect two increments and their dependencies, verify and boot
the reconstructed backup and find the newest recoverable receipts after separate parent, file and WAL faults.

The [backup rehearsal](fieldwork/operations.md#losing-the-order-server) continues §9. Run `sh tests/backups.sh` with
both images cached. All 12 scenarios passed across 17.12 and 18.7. Compare two clean restores and an older dump, recover
the escrow key, measure loss and elapsed time and reject key, digest and retention failures.

The [full volume lab](fieldwork/quota.md) continues §9. Run `sh tests/quota.sh` with both images cached. All 12
scenarios passed across 17.12 and 18.7. Recover table, temporary, log and WAL space separately. Check the tablespace
move, log rotation, retention and bind redaction, local alerts across a monitor outage and writes after restart.

The [maintenance lab](fieldwork/maintenance.md) starts §9. Run `sh tests/maintenance.sh` with both images cached. All 12
scenarios passed across 17.12 and 18.7. Tune autovacuum, release the oldest reader, verify freezing and test synthetic
wraparound alerts. Compare sampled table lock spans and space across five operations. All 53 manual tests passed.

The [rollout rehearsal](fieldwork/operations.md#application-migrations) finishes §8. Run `sh tests/rollout.sh` with both
images cached. All six scenarios passed across 17.12 and 18.7. Roll back with a v2 update in flight, compare both
clients on primary and standby and block contraction on a unit error. All 52 manual tests passed.

The [streaming lab](fieldwork/stream.md) continues §8. Run `sh tests/stream.sh` with both images cached. All 12
scenarios passed across 17.12 and 18.7. Check read routes against replay, release a held snapshot, measure COPY
backpressure and client memory, disconnect and validate a complete retry.

The [outbox lab](fieldwork/outbox.md) continues §8. Run `sh tests/outbox.sh` with the Node service prerequisites. All 12
scenarios passed across 17.12 and 18.7. Kill publishers and consumers around delivery commits, reclaim leases, reject
stale workers and reconcile seven jobs, two credits and a poison message after recovery.

The [booking replay lab](fieldwork/replay.md) continues §8. Run `sh tests/replay.sh` with the Node service
prerequisites. All 12 scenarios passed on 17.12 and 18.7. Drop a COMMIT reply, reconcile one debit, bound retries after
competing writes and verify receipts and stock after crash recovery.

The [pooling lab](fieldwork/pooling.md) continues §8. Cache the three pinned Debian packages alongside the Node service
prerequisites and run `sh tests/pooling.sh`. All ten scenarios passed across both releases. Compare direct sessions and
three PgBouncer modes, check state after reuse and reject cross-tenant lookups.

The [Node service lab](fieldwork/service.md) continues §8. Run `sh tests/service.sh` with both images cached, Node 26
and dependencies installed. The 12 scenarios cover HTTP round trips, worker publication, migrations, query budgets, pool
leaks, checkout and statement timeouts and reserved access on both releases.

The [client lab](fieldwork/libpq.md) starts §8. Run `sh tests/libpq.sh ARCHIVE_DIRECTORY` with both source archives and
images cached. Omit the directory to reuse `.libpq`. All 12 cases checked the example, an alternative and four rejected
views per pin. The static clients exercise SCRAM, binding, cancellation, pipeline recovery, COPY, ECPG and large
objects.

The [budget lab](fieldwork/budget.md) finishes §7. Run `sh tests/budget.sh` with both images cached. All 24 scenarios
passed across 17.12 and 18.7. Measure stock churn, temporary files, peak backend memory, connections, bloat and live
vacuum progress. Reject unsafe replays against repeat-derived limits. All 45 manual tests passed.

The [planner lab](fieldwork/planner.md) continues §7. Run `sh tests/planner.sh` with both images cached. All 16
scenarios passed across 17.12 and 18.7. Check executed plans and results through ten reversible changes, from route skew
to parallel worker scarcity. All 44 manual tests passed.

The [diagnosis lab](fieldwork/diagnose.md) continues §7. Run `sh tests/diagnose.sh` with both images cached on a
disk-backed Linux checkout with direct I/O and 64 MiB free. All 12 scenarios passed across 17.12 and 18.7. Match backend
counters, waits and logged plans, then compare a repaired lookup with the original and regressed views under equal warm
load. All 43 manual tests passed.

The [load lab](fieldwork/load.md) starts §7. Run `sh tests/load.sh` with both images cached and 1792 MiB available to
Docker. All 12 scenarios passed across PostgreSQL 17.12 and 18.7. Compare repeated cold and warm pgbench runs,
transaction percentiles and saturation against committed counter totals. All 42 manual tests passed.

The [stock lab](fieldwork/wal.md) finishes §6. Run `sh tests/wal.sh` with both images cached. All 18 scenarios passed
across PostgreSQL 17.12 and 18.7. Track buffer eviction, checkpoint positions and first-write images, then verify
committed and pending rows after crash replay. All 41 manual tests passed.

The [ticket index lab](fieldwork/btree.md) continues §6. Run `sh tests/btree.sh` with both images cached. All 18
scenarios passed across PostgreSQL 17.12 and 18.7. Compare leaf splits at two fillfactors, expand posting lists and
check tree height, sibling links, heap references and logical results through churn. All 40 manual tests passed.

The [parcel heap lab](fieldwork/heap.md) continues §6. Run `sh tests/heap.sh` with both images cached. All 18 scenarios
passed across PostgreSQL 17.12 and 18.7. Compare retained and fresh snapshots, follow HOT and indexed updates and
rollback, then check pruning, freezing and index-only heap fetches. All 39 manual tests passed.

The [receipt storage lab](fieldwork/storage.md) continues §6. Run `sh tests/storage.sh` with both images cached and 1792
MiB available to Docker. All 14 scenarios passed across PostgreSQL 17.12 and 18.7. Check the tablespace link, two main
segments, auxiliary forks and TOAST chunks through update and vacuum. All 38 manual tests passed.

The [live query trace](fieldwork/executor.md#follow-a-live-query) starts §6. Run `sh tests/processes.sh` with both
images cached. All 14 scenarios passed across PostgreSQL 17.12 and 18.7. Match the connection, view rewrite and parallel
plan to worker waits, Linux PIDs, vacuum progress and checkpoint logs. All 37 manual tests passed.

The [dispatch charge lab](fieldwork/languages.md) completes §5. Follow the
[build instructions](fieldwork/languages.md#prepare-once) and run `sh tests/languages.sh "$archives"`. A damaged package
copy was rejected and all 20 Docker scenarios passed across 17.12 and 18.7. Compare PL/pgSQL, PL/Tcl, PL/Perl and
PL/Python on integer conversion, NULL, negative charges, creation and execution privileges and interpreter file access.
All 36 manual tests passed.

The [dispatch alerts lab](fieldwork/triggers.md) continues §5. Run `sh tests/triggers.sh` with both images cached. All
24 Docker scenarios passed across PostgreSQL 17.12 and 18.7. Check rewrite plans, trigger order, recursion, transition
tables, deferred and DDL receipts, then trace notifications across commit, rollback and reconnect. All 35 manual tests
passed.

The [batch routines lab](fieldwork/routines.md) continues §5. Run `sh tests/routines.sh` with both images cached. All 22
Docker scenarios passed across PostgreSQL 17.12 and 18.7. Check role privileges, compare snapshots and parallel plans
and reconcile receipts after a post-commit error. All 34 manual tests passed.

The [dispatch lock lab](fieldwork/locks.md) continues §5. Run `sh tests/locks.sh` with both images cached. All 18 Docker
scenarios passed across PostgreSQL 17.12 and 18.7. Reconstruct a queue and deadlock, cancel a waiter and check the
victim retry. Reconcile prepared work after restart with late and cross-database decisions. All 33 manual tests passed.

The [cash desk lab](fieldwork/isolation.md) starts §5. Run `sh tests/isolation.sh` with both images cached. All 16
Docker scenarios passed across PostgreSQL 17.12 and 18.7. Compare statement and transaction snapshots, lost updates and
write skew. Inspect both predicate locks and check exact balances after retrying the transaction that failed with 40001.
All 32 manual tests passed.

The [shipment lab](fieldwork/json.md) completes §4. Run `sh tests/json.sh` with both images cached. All 24 Docker
scenarios passed across PostgreSQL 17.12 and 18.7. Compare corrected JSON_TABLE lines with relational rows, check
missing and null notes, and inspect both GIN strategies for containment, SQL/JSON paths and key existence. All 31 manual
tests passed.

The [search lab](fieldwork/search.md) in `32b6124` completes the second §4 task. Run `sh tests/search.sh` with both
images cached. All 24 Docker scenarios passed across PostgreSQL 17.12 and 18.7. Compare English and Spanish stems,
phrase scores, highlights and typo precision before and after corrections. Check both GIN plans and index sizes. All 30
manual tests passed.

The [index lab](fieldwork/indexes.md) compares six access methods and operator classes on ordered and shuffled heaps.
Run `sh tests/indexes.sh` with both images cached. Check executed plans, exact matches, BRIN rechecks, index bytes and
batch WAL against unindexed baselines. The lab completes the first §4 task with key order, expression matching, partial
uniqueness, INCLUDE and index-only heap fetches before and after an update and vacuum. The lab landed in `2c7e6ed` and
`c0e6509`. The final suite passed all 26 Docker cases across PostgreSQL 17.12 and 18.7 and all 29 manual tests.
`pnpm test`, `pnpm lint`, `pnpm format:check` and `pnpm build` also passed.

The [SQLite port](fieldwork/portability.md) completes §3. Run `sh tests/portability.sh` with both images cached, Python
3.11+ and SQLite 3.31+. The checks compare ordered dispatch reports across two fixtures, reproduce four differences,
accept an alternative query and reject wrong reports and a file attachment.

The [manifest lab](fieldwork/schema.md) reconstructs two tables as curator and clerk. Run `sh tests/schema.sh` with both
images cached. It checks metadata visibility, reconstructed definitions and foreign key behavior across two fixtures.

The [locale lab](fieldwork/locale.md) checks normalization, client bytes, provider order, case folding and versions. Run
`sh tests/locale.sh` with both images cached. It checks a failed and repaired change from libc C to ICU, the rebuilt
unique index and collision reports on fresh data. The lab changes the column collation, keeping the provider libraries
fixed. Three time zone cases check session rendering, both directions of AT TIME ZONE and the default and explicit
offsets for repeated and skipped New York times.

The [function lab](fieldwork/functions.md) checks 36 cases on both pins. Run `sh tests/functions.sh` with both images
cached. Each [case](fieldwork/functions) needs `probe null`, `probe empty`, `probe boundary` and `reject`. The ledger
checks all 31 Chapter 9 sections separately from the five cases for sections 10.2–10.5 and 36.2.5. These cover
overloads, casts, polymorphic arrays, UNION and CASE. MERGE, triggers, event triggers and statistics run against scratch
objects. The packing exercise checks a view before and after changing the data.

The [type lab](fieldwork/types.md) checks every Chapter 8 family and transaction snapshots in 27 cases. Run
`sh tests/types.sh` with both pinned images cached. The suite checks exact results and SQLSTATEs, harbour and depot, an
alternative view, rejected submissions and container cleanup. The ledger checks Chapter 8 families against each manual
inventory. Keep the 183 SQL command fixtures in `fieldwork/reference` separate.

## Workspace and working agreement

The checkout moved to `/home/shared/github/romeosarkar10x_course/postgresql`. If the shell has stale group membership,
start in `/tmp` and run commands inside this shell.

```sh
newgrp shared << 'SHARED'
cd /home/shared/github/romeosarkar10x_course/postgresql || exit 1
git status --short -uall
SHARED
```

Reuse local archives and caches in `/tmp/course-manual`, `/tmp/lab-debs` and the checkout's `.ecpg` and `.seclabel` when
available.

Keep `TODO.md` and `HANDOFF.md` until the work is done. Use one fresh `gpt-6.3-astra` agent at medium reasoning per
implementation task with only that task's context. Work sequentially. The parent verifies and commits one change before
starting the next agent. Ask questions via chat only.
