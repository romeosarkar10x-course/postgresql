# Manual coverage

The [published counts](coverage.txt) show **0/14,711** independently passed entries on 17.12 and **0/14,975** on 18.7.
The [mappings](reviews.tsv) link all 623 [course objectives](../audit/course.tsv) to 788 core entries on 17.12 and 795
on 18.7. No learner passes were collected. Most manual entries still need teaching material and prerequisite review.

Run from the repository root with Python 3.9+.

```sh
python3 -B -m unittest discover manual
python3 manual/ledger.py check
python3 manual/ledger.py export > /tmp/manual-coverage.tsv
python3 manual/ledger.py diff 17.12 18.7 > /tmp/manual-changes.tsv
```

## Coverage and gaps by major

[Read the report](coverage.txt) by release. Each total counts applicable manual entries once. The two breakdowns show
where material is missing, explained, guided or blocked. The short list names mapped entries still below guided practice
and any blocked entries. To include guided work awaiting independent evidence and every unmapped topic, export the full
outstanding list for each pin.

```sh
python3 manual/ledger.py gaps 17.12 > /tmp/gaps-17.tsv
python3 manual/ledger.py gaps 18.7 > /tmp/gaps-18.tsv
```

Use `missing_skill`, `prerequisites`, `exercise` and `test` to plan the next check. Confirm suggested prerequisites
against the source. On both pins Linux labs leave SSPI and BSD authentication as
[optional reading](../fieldwork/providers.md#optional-reading-for-other-platforms). They still count. The recorded
absence of pg_overexplain on 17.12 points to the 18.7 module. Verify [exclusions](exclusions.tsv) against both manuals
before sign-off. The checker validates references, while a reviewer must confirm the reasons. No release qualifies for
complete core coverage until every applicable entry passes independently and every exclusion has been reviewed.

**Production readiness remains unassessed on both releases.** The
[scripted capstone](../audit/README.md#reproduce-from-the-repository-root) checks a reference deployment and rejected
changes. A reviewer still needs a blind repeat and the [human rubric](../fieldwork/capstone.md#reviewer-rubric). Record
that decision separately. A capstone grade grants no manual passes and the ledger cannot certify readiness.

## Find a course objective

Search the space-separated `existing` column by whole ID. For example, to find the entries for `seat-reservation`, run
`awk -F '\t' '$7 ~ /(^| )seat-reservation( |$)/' manual/reviews.tsv`. The matching row gives the prerequisites, roadmap
section, primary exercise, teaching status and next skill to demonstrate for the manual topic. Consult the
[audit](../audit/README.md) for each individual objective's check and remaining review.

The links group tasks by a skill they exercise. For example, `payment-runs` uses two row numbers to identify runs while
`price-steps` compares a value with the preceding row using `lag`. Mixed tasks can link to several topics. Operational
reports over synthetic rows still need practice on a running system. A link may describe just one step of a project or
migration. The report counts each distinct course ID once per release regardless of how often it occurs.

On 2026-12-25, `./tests/verify.sh both` exercised the 529 non-lab app tasks on 17.12 and 18.7. It checked the version of
each server before running the app and verified saved progress after a restart. The replay checks the feedback on
decision and matching tasks. It does not execute each choice as SQL.

Two checks exposed differences on 18.7. [Planner desk](../server/observations.ts) now reads the decimal actual row
counts in text plans and still requires the same counts across plan modes.
[Supplier assignments](../content/programs/vendor-links.json5) recognizes both `foreign_key_violation` and
`restrict_violation` on parent deletion. It verifies that the item and its two assignments survive and rejects a
cascading delete.

For 18.7, the initial review found guided material for 154 entries and decision explanations for 25. The `optional-code`
question explicitly asks about PostgreSQL 17 and remains unverified for 18.7. Six other guided entries come from earlier
migration and comparison drills. Four guided entries cover
[cluster initialization](../fieldwork/operations.md#initialize-a-cluster) on both releases. Five more on each release
cover [settings precedence](../fieldwork/operations.md#trace-settings-across-a-restart). The
[psql lab](../fieldwork/operations.md#script-a-transfer-with-psql) guides five entries, including the client overview
previously linked only to a rollback question. The [utility lab](../fieldwork/utilities.md) covers the other 34 Part VI
applications on each pin. It adds 32 guided entries on 17.12, including a local pg_dump exercise that leaves migration
compatibility open. It adds 29 on 18.7. The [five-role lab](../fieldwork/operations.md#separate-five-roles) adds guided
membership, logging and schema path checks on both pins and verifies row security on 18.7. The
[authentication lab](../fieldwork/operations.md#authenticate-local-clients) adds six entries and moves ordered
authentication rules from explained to guided on each pin. The [provider exercise](../fieldwork/providers.md) includes
the [Kerberos lab](../fieldwork/gss.md) and adds eight guided entries and two explained topics on both releases, plus
one guided [OAuth exercise](../fieldwork/providers.md#trace-an-oauth-grant) on 18.7. The
[source build](../fieldwork/operations.md#build-postgresql-from-source) adds three guided entries on each pin for Make,
installation paths and shared libraries. The [package lab](../fieldwork/operations.md#install-postgresql-packages) adds
a guided entry for binary installation on each release.

The [order design lab](../fieldwork/orders.md) adds guided checks for NOT NULL, range constraints and SET CONSTRAINTS on
both releases. It moves identity and dependency tracking from explained to guided. Both releases now exercise NULLS NOT
DISTINCT through this lab, moving that entry from explained on 17.12 and missing on 18.7 to guided. Two-client runs on
both releases also test exclusion conflicts and a volatile function that locks a line before reading its refund sum at
Read Committed.

The [table lab](../fieldwork/tables.md) adds five guided entries on each release for pg_class, inheritance, declarative
partitioning, foreign data and CREATE FOREIGN TABLE. It also exercises temporary and unlogged behavior under the
existing CREATE TABLE parameters entry.

The [partition lab](../fieldwork/partitions.md) adds four guided entries on each release for pg_partitioned_table,
maintenance, ATTACH and DETACH. Comparing actual scans with pruning disabled and enabled moves pruning from explained to
guided. Concurrent retention and pruning with runtime parameters remain open.

The [view lab](../fieldwork/views.md) adds three guided entries per release for updating views, CREATE MATERIALIZED VIEW
and DROP VIEW. It also exercises dependency tracking, nested check options and refresh with a reader holding a snapshot.

The [SQL reference lab](../fieldwork/reference.md) guides all 183 SQL commands on each pin. The
[case files](../fieldwork/reference) match both manual inventories by filename stem. Each case checks results and at
least one expected SQLSTATE. Coverage is per command, with individual syntax forms tracked separately. Subscription
definitions stay offline. SECURITY LABEL uses a regression provider that validates labels without enforcing an access
policy. Changing a case invalidates fingerprints for entries linked to the reference lab.

The [type lab](../fieldwork/types.md) adds guided integer, monetary and floating-point checks on both releases and
extends existing decimal practice to signed overflow after rounding. Nine additional guided entries cover characters,
binary data, bit strings, Boolean values, dates and times, intervals, network addresses, geometry and XML. The lab also
extends existing UUID practice. Thirteen more guided entries cover serial declarations, enums, arrays, composites,
domains, ranges and multiranges, object identifiers, WAL positions, snapshots, text search, JSON, JSON paths and
pseudo-types. The [cases](../fieldwork/types) use manual topic IDs and contribute to fingerprints independently of the
SQL command cases.

The [function lab](../fieldwork/functions.md) links sections 9.1–9.31 on both pins. Seventeen gain guided entries,
including MERGE support, system administration, triggers and statistics. Fourteen retain their primary exercises. Each
[case](../fieldwork/functions) contributes to the lab fingerprint and checks values, result types and errors. Five more
guided entries per release cover sections 10.2–10.5 and polymorphic types in 36.2.5. The inventory check separates those
cases from the Chapter 9 set. Individual signatures still need review.

The [locale lab](../fieldwork/locale.md) extends string practice with Unicode normalization and version-specific case
folding. Four more guided entries per release cover client conversion, nondeterministic collations, provider versions
and indexes after a collation change. The lab also extends AT TIME ZONE practice and adds two guided entries on each pin
for session rendering and invalid or ambiguous local timestamps. Its [cases](../fieldwork/locale) contribute to
fingerprints.

The [manifest lab](../fieldwork/schema.md) adds four guided entries per release for information_schema.tables, columns,
table_constraints and pg_namespace. It extends pg_class, pg_attribute, pg_attrdef and pg_constraint practice by
rebuilding the same tables with owner and column-reader privileges.

The [SQLite port](../fieldwork/portability.md) adds five guided entries per release for SQLSTATEs, date input, keywords,
supported SQL features and identifier limits. The [cases](../fieldwork/portability) include four minimal probes and a
dispatch report checked before and after adding shipments. They contribute to the lab fingerprint.

The [index lab](../fieldwork/indexes.md) adds three guided entries per release for B-tree, SP-GiST and GIN. It extends
hash, GiST, BRIN and operator class practice with executed plans, scan comparisons and write measurements. Two more
guided entries per release cover multicolumn and unique indexes. The lab also extends ordering, expression, partial and
index-only scan practice with contrasting plans and heap fetch counts around an update and vacuum.

The [search lab](../fieldwork/search.md) extends document and query parsing practice with English and Spanish notices.
Eight new guided entries per release cover configuration testing, parsers, stemming, stop words, ranking, highlighting,
stored vectors and GIN. Two more cover pg_trgm operators and index support. The lab measures precision before and after
corrections and compares index sizes on the same corpus.

The [JSON lab](../fieldwork/json.md) adds four guided entries per release for JSON input, document design, processing
and path filters. It extends containment, JSON_TABLE and indexing practice by checking corrected shipments against
relational line items under both JSONB GIN operator classes.

The [isolation lab](../fieldwork/isolation.md) adds guided serialization failure handling on each release and moves Read
Committed from missing to guided on 18.7. Two clients compare snapshots, lose a debit and reproduce write skew. The
checks observe predicate locks and verify a fresh decision and exact balances after each serialization failure.

The [dispatch lock lab](../fieldwork/locks.md) moves deadlocks from explained to guided on each pin. It adds five guided
entries per release for statement and deadlock timeouts, pg_locks, pg_prepared_xacts and two-phase transactions. The
checks extend table, row and advisory lock practice with a live wait queue, cancellation, lock timeout and rollback to a
savepoint. A decision log drives recovery after restart, including a late outcome and a separate database.

The [batch routines lab](../fieldwork/routines.md) moves function volatility and PL/pgSQL transaction management from
explained to guided. It adds guided entries for parallel labeling, records, dynamic cursor opening and FETCH on both
pins. Checks compare plans, caller privileges, statement snapshots and committed receipts after a simulated failure.

The [dispatch alerts lab](../fieldwork/triggers.md) moves trigger behavior from explained to guided and adds four guided
entries per release for update rules, rules versus triggers, event trigger behavior and PL/pgSQL event triggers. The
client transcript checks delivery across transaction boundaries and a fresh subscription after disconnect.

The [language lab](../fieldwork/languages.md) adds nine guided entries on each release. It tests one fee calculation
with NULL, zero, a large integer and negative input in four languages. Compare errors, function creation and execution
rights, then explain which layer rejects or allows a read of the same disposable file.

The [process lab](../fieldwork/executor.md#follow-a-live-query) extends the activity view exercise and adds seven guided
entries per release for the query path, connection, analysis, rewrite, planner, Linux processes and vacuum progress. The
[executor tour](../fieldwork/executor.md#trace-the-executor) adds guided practice on 18.7. On both pins, compare
requests, scan callbacks and blocking sort input with the executed plans and the indexed retry.

The [storage lab](../fieldwork/storage.md) extends the TOAST mapping exercise and adds six guided entries per release.
Check tablespace paths, file layout, free space and visibility maps, the unlogged initialization fork and on-disk TOAST
chunks before and after update and vacuum.

The [heap lab](../fieldwork/heap.md) extends the HOT and visibility map exercises and adds five guided entries per
release. Trace system columns, page headers and line pointers through rollback, pruning and freezing. Compare map bits
with executed index-only scans.

The [ticket index lab](../fieldwork/btree.md) adds four guided entries per release. Compare splits and posting lists on
separate fixtures, inspect B-tree pages and verify parent links, root descent and heap coverage with amcheck.

The [stock lab](../fieldwork/wal.md) adds three guided entries per release for buffer inspection, eviction and WAL
inspection. It moves WAL configuration from explained to guided and extends the WAL introduction and pg_waldump
exercises with two update ranges and crash replay.

The [load lab](../fieldwork/load.md) adds four guided entries per release. Sweep client counts with custom scripts,
reconcile transaction logs and distinguish retries from failed transactions.

The [diagnosis lab](../fieldwork/diagnose.md) adds three guided entries per release for pg_stat_io, pg_stat_statements
and auto_explain. Match live probes to Linux counters, identify a regression and verify the repair.

The [planner lab](../fieldwork/planner.md) adds two guided entries per release for JIT decisions and the GEQO threshold.
It moves parallel worker availability from explained to guided and extends statistics, pruning, prepared plan, work_mem
and EXPLAIN ANALYZE practice with ten reversible experiments.

The [budget lab](../fieldwork/budget.md) adds five guided entries per release for shared buffers, maintenance memory,
hash limits, database statistics and pgstattuple. Compare projected demand to live churn measurements and reject faster
runs that lose writes or exceed limits.

The [client lab](../fieldwork/libpq.md) adds 22 guided entries per release. Compare six protocol flows with blocking,
asynchronous and pipeline calls, COPY in both directions, ECPG host variables and transactional large-object operations.

The [Node service lab](../fieldwork/service.md) adds a guided superuser connection reserve check on both releases and
verifies max_connections on 18.7. It also exercises statement timeouts, exact numeric values and timestamps in HTTP
requests.

The [pooling lab](../fieldwork/pooling.md) links six existing guided entries per release. Follow a setting, temporary
table, SQL prepared statement and advisory lock across reuse. Compare DISCARD ALL with transaction cleanup and trace
named protocol statements through PgBouncer.

The [booking replay lab](../fieldwork/replay.md) links four existing guided entries per release. Claim a key with
INSERT, reconcile a lost COMMIT response, check rollback on a rejected debit and retry the whole transaction after a
serialization failure.

The [incremental backup lab](../fieldwork/incremental.md) adds guided entries for incremental backups and WAL
summarization on both releases. It also links three existing utility entries for capture, reconstruction and
verification.

The [backup rehearsal](../fieldwork/operations.md#losing-the-order-server) adds four links per release and moves cluster
globals from explained to guided. Capture a base, archive completed segments, verify the manifest and restore the
clerk's privileges. The [point-in-time lab](../fieldwork/pitr.md) now supplies the primary archive recovery exercise for
both releases and adds recovery target configuration. Inspect the stop record and reconcile later sales before reopening
the till.

The [turnstile capstone](../fieldwork/capstone.md) adds one guided entry per release for adding a column. Inspect the
values assigned to historical rows and concurrent old and new clients, including writes after rollback. The fingerprint
includes the post-crash grader and negative replay checks. The human rubric and capstone outcome stay separate from
individual manual passes.

The [Incident Room](../fieldwork/incidents.md) adds one entry per release for reading activity statistics. Compare
current session states and waits with a fresh snapshot after intervention. The fingerprint includes the repair probes,
replay and submission helpers, review rubric and both release checks.

The [upstream review](../fieldwork/upstream.md) adds eleven entries per release covering the report, repository, C
formatting, regression, isolation and TAP checks, translation, HTML build, acronyms, glossary and color. Compare the
pristine and deliberately damaged clients with the reapplied patch.

The [backend trace](../fieldwork/internals.md) adds seven entries per release covering catalog declarations, initial
data, bootstrap format, row estimates and three backup manifest objects. Trace integer equality with GDB and compare the
decoded heap checksum with the backup verifier.

The [scan callbacks](../fieldwork/callbacks.md) add six entries per release for foreign scans, sampling, custom scans,
table and index access methods and a custom WAL resource manager. Match the recovered marker to the flushed LSN.

The [server modules](../fieldwork/modules.md) add five entries per release covering the language handler, worker,
decoding callbacks, archive retry and shutdown. A sixth entry on 18 covers synthetic OAuth authorization.

The [parcel counter](../fieldwork/pgxs.md) adds nine entries per release for PGXS, extension files, updates, C
functions, planner support, types, operators, aggregates and SPI memory. It also exercises the existing cast entry.
Check a dependent view after upgrading and preserve the original counts through removal.

The [meter lab](../fieldwork/series.md) links external extensions, series generation and partition maintenance on both
releases. Check the refresh after a missed tick and reconcile restored readings with retained totals.

The [foreign receipt lab](../fieldwork/fdw.md) links connection options, transaction management and remote query
optimization on each release. Trace join placement and reconcile a partial commit after restart.

The [spatial and vector lab](../fieldwork/spatial.md) moves the Appendix H external extensions entry to guided on both
releases. Verify the delivery radius, then measure HNSW recall against exact neighbors under two resource limits.

The [bundled lab](../fieldwork/bundled.md) maps the Appendix F module headings and catalog entries, including the SPI
group and its four examples, and both Appendix G programs on each release. It retains the existing hstore comparison and
explains external extension compatibility separately. The container exercises disabled SELinux detection only.

The [managed incident](../fieldwork/managed.md) links pg_dump, pg_restore and pg_stat_activity on both releases. Compare
a live export with receipts before choosing whether to reconnect or recover.

The [patch lab](../fieldwork/patch.md) adds the minor migration warnings and memory context view on each release, plus
the major migration notes on 18.7. Test generated totals, compare client errors and prove fallback after a denied write.

The [cutover lab](../fieldwork/cutover.md) adds two guided upgrade entries per release. Compare replication with
copy-mode pg_upgrade, keep checkout requests arriving through both pauses and recover acknowledged sales before
reopening the original cluster.

The [Patroni lab](../fieldwork/patroni.md) extends the guided failover entry on both pins. Check the writer lease,
direct probes, retry count and elapsed time for three separate faults and verify streaming after rejoin.

The [fencing lab](../fieldwork/fence.md) adds two guided entries per release for timeline history and rewind notes. It
extends pg_rewind practice on both pins and brings failover to guided on 18.7. Test the old endpoint before promotion
and after rejoin, then match both servers to the client ledger.

The [CDC lab](../fieldwork/cdc.md) adds seven guided entries per release. Compare origin progress with a decoded commit,
verify a filtered initial copy and partition routing, restore replica identity, expand a column list and resolve a
conflicting insert before retrying the transaction.

The [slot lab](../fieldwork/slots.md) adds three guided entries per release. Compare the physical and logical slots in
`pg_replication_slots`, measure WAL and catalog retention and reconcile each consumer after checkpoint invalidation.

The [replication lab](../fieldwork/quorum.md) extends streaming monitoring and adds four guided entries per release.
Trace cascading replay, compare priority and quorum waits, measure commit time and explain cancellation versus retained
dead tuples.

The [physical integrity lab](../fieldwork/integrity.md) adds two guided entries per release for data checksums and
corruption repair. It extends the existing pg_amcheck and pg_checksums exercises with independent index and heap faults.

The [full volume lab](../fieldwork/quota.md) extends tablespace practice and adds four guided entries per release.
Identify the files behind lost headroom, recover from disk exhaustion, rotate logs and verify parameter suppression.

The [maintenance lab](../fieldwork/maintenance.md) extends autovacuum tuning and moves space recovery and wraparound
prevention from explained to guided. Two new guided entries per release cover MultiXact age and routine reindexing.
Measure freeze progress after releasing an old snapshot and compare lock spans and space on fresh fixtures.

The [rollout rehearsal](../fieldwork/operations.md#application-migrations) links four entries per release. Expand the
table, resume a backfill around a locked row and trace Read Committed visibility through rollback. Repairing an invalid
concurrent index moves that entry from explained to guided.

The [streaming lab](../fieldwork/stream.md) links four entries per release. Trace a repeatable read snapshot, inspect
backend activity, distinguish received and replayed WAL and restart a COPY download. The replication monitoring entry
moves from explained to guided.

The [outbox lab](../fieldwork/outbox.md) links four existing guided entries per release. Compete for jobs with SKIP
LOCKED, trace committed and rolled-back deliveries and use a unique receipt to credit each event once.

Four entries still need their primary project, rehearsal, terminal or source material reviewed on 18.7. Secondary links
do not change these statuses. Neither a mapping nor a scripted run adds a pass. The checker requires every audited ID to
reach a core entry in both reviewed releases.

## Counting

Each [snapshot](README.md) contributes one row per exact version and ID. Each structural entry, object except a `form`,
synopsis and reference term counts once. These are inventory entries and may teach related skills. The export also
retains overlapping forms and candidate alternative or platform passages as review aids outside both numerator and
denominator. A pass on a parent never propagates to its children. Each report splits the same denominator twice, by
manual part (including front and back matter) and by primary [roadmap](../TODO.md) section. Zero applicable entries
gives 0/0. Section assignments are provisional.

[Section defaults](ledger.py) explicitly cover every chapter, appendix, reference division and Part VI utility.
Subtopics, objects and variants inherit the nearest assignment, with §1 reserved for general inventory work. For
example, system catalogs and views fall under schema inspection in §3, while catalog declarations belong to §13. The
logical decoding chapter defaults to §10 and its output plugin section to §13. Utilities follow their main exercise,
including pgbench in §7, pg_combinebackup in §9 and pg_rewind in §10. An individual review overrides only its own row.
The psql overview and its scripting lab both use §2.

When adding snapshots, assign new chapters, appendices, reference divisions and utilities in `SECTIONS`. Each anchor
must exist in at least one registered snapshot. The pinned 18.7 inventory adds OAuth validator modules in §13 and a
logical replication upgrade section in §11, both absent from 17.12.

[Exclusions](exclusions.tsv) document specific absences across releases. Give the exact ID, affected release, comparison
release, matching source from that release and reason. Resolve sources as in the [inventory](README.md). No existing
entry may be removed from the denominator, even when blocked. Inspect removed or renamed IDs manually before
interpreting absence as a version restriction.

### Optional third-party dependencies

Track these [roadmap](../TODO.md) tasks separately. No external installations or passes are assumed. Entries about
external projects in Appendix H still count as manual material. Bundled modules such as hstore remain in scope.

| Section | Optional dependency                         | Skill to demonstrate                            |
| ------- | ------------------------------------------- | ----------------------------------------------- |
| 8       | PgBouncer                                   | Compare pooling modes and session state         |
| 10      | [Patroni and etcd](../fieldwork/patroni.md) | Fence and rejoin a former primary               |
| 12      | [pg_cron](../fieldwork/series.md)           | Compare missed and overlapping refreshes        |
| 12      | [PostGIS](../fieldwork/spatial.md)          | Verify spatial distances and coordinate systems |
| 12      | [pgvector](../fieldwork/spatial.md)         | Compare nearest-neighbor results                |

## Review an entry

Rows without an explicit review start at `missing`. Their `prerequisites` field begins with `Suggested: ` and gives a
starting skill inherited from the nearest manual topic in `STARTING_SKILLS` in [ledger.py](ledger.py). For example,
pg_combinebackup options assume familiarity with a base backup, its manifest and recovery WAL. The same suggestion
applies to related reference terms and candidate passages. When adding a roadmap anchor, supply a starting skill too.
Check these suggestions against the individual topic before recording a review. They confer no teaching or pass credit.

A review replaces the suggestion only for its exact version and ID. Children keep their own inherited suggestions. Empty
exercise, test, evidence or reviewer fields mean no record yet. Add at most one tab-separated override per exact version
and ID in [reviews.tsv](reviews.tsv). Give prerequisite skills, a section number, space-separated
[course IDs](../audit/course.tsv) in `existing`, a primary ID in `exercise`, and the remaining skill or blocker. The
export joins each ID to its runner and check source in order. Use [audit instructions](../audit/README.md) to run them.
A link can identify related material from a different release.

- `missing` includes unverified mappings and gaps in teaching.
- `explained` indicates an explanation. `guided` indicates a related exercise or walkthrough. Neither asserts a passing
  test on this release.
- `blocked` requires the reason in `missing_skill`.
- `passed` requires a reviewed independent attempt on this exact release. Clear the gap, name the reviewer and set
  `evidence` to a repository-relative JSON path under `audit/passes/`.

Use a JSON object with matching `version`, `id`, `exercise`, `reviewer` and exported `fingerprint`, a distinct
pseudonymous `learner`, boolean `independent` set to true, `verdict` set to `passed`, a written `explanation` and
`result`, and the repository-relative `artifact` path under `audit/passes/` with its lowercase hex `sha256`. Retain a
sanitized attempt with the evidence required in §1. A reviewer must verify identity, independence, relevance, release
and replay. The checker verifies record consistency and files only.

## Update a release

1. Keep the previous snapshots and mappings while adding the [new pinned inventory](README.md) and checksum. Run
   `diff OLD NEW` for each minor and before adopting a major. The 17.12 to 18.7 comparison gives 716 additions, 393
   removals, 507 changed rows (including numbering and anchor changes) and 684 unchanged mapped rows to retest. Check
   prose and release notes separately.
2. Review changes and unmapped rows. The diff lists old and new checks and includes unchanged mapped IDs as `retest`.
   Rerun the affected checks using the audit instructions and review test results before adding new records. The tool
   does not execute labs. New versions always start missing. Never copy passes between releases.
3. For same-release corrections the checker rejects stale pass fingerprints when row data, mapping, linked audit rows,
   runners or check sources change. Reopen the review as missing, clear the evidence link, record the gap and rerun the
   checks. Also reopen manually for behavior changes outside these inputs, including fixture or dependency changes. Once
   every objective has been mapped on a new release, include it in `validate_mappings` and its release tests.
4. Review the export, then regenerate with `python3 manual/ledger.py report > manual/coverage.txt`. Inspect the diff and
   rerun the offline suite and the [course audit checks](../audit/README.md). The published inventory digests and
   offline counts catch snapshot drift. Revalidate against the pinned manuals before accepting new baselines.
