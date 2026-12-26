# Advanced PostgreSQL course roadmap

Build on the [production skills path](README.md#production-skills-path), [projects](fieldwork/projects/README.md) and
[live rehearsals](fieldwork/operations.md#browser-labs). Check a box when the course teaches the capability and
reproducible checks verify it on the applicable releases. For assessment tasks, build and test the exercise, evidence
collection and rubric now. Independent demonstrations and human review come later. Only
[reviewed learner evidence](manual/LEDGER.md#review-an-entry) can establish a pass.

## 1. Establish coverage and a definition of done

Use the two versioned manuals below to define core coverage. The numbers below assign work to sections of this roadmap.
They describe planned coverage. Measure actual coverage at the level of individual manual entries.

| Manual area                | [PostgreSQL 17](https://www.postgresql.org/docs/17/index.html) | [PostgreSQL 18](https://www.postgresql.org/docs/18/index.html) | Roadmap sections |
| -------------------------- | -------------------------------------------------------------- | -------------------------------------------------------------- | ---------------- |
| Preface, tutorial          | Preface, 1–3                                                   | Preface, 1–3                                                   | 1–3, 13          |
| SQL                        | 4–15                                                           | 4–15                                                           | 3–5, 7           |
| Administration             | 16–31                                                          | 16–31                                                          | 2, 6–7, 9–11, 13 |
| Client interfaces          | 32–35                                                          | 32–35                                                          | 3, 8             |
| Server programming         | 36–49                                                          | 36–50                                                          | 5, 10, 13        |
| Reference                  | VI.I–III                                                       | VI.I–III                                                       | 1–13             |
| Internals                  | 50–69                                                          | 51–70                                                          | 3–4, 6–10, 13    |
| Appendices and back matter | A–O, bibliography, index                                       | A–O, bibliography, index                                       | 1–4, 8, 11–13    |

- [x] Record a dated inventory for each installed minor release from its matching documentation. Give every chapter,
      subsection, appendix, SQL command, client and server utility a stable ID and source link. Expand grouped pages
      into individual types, functions, operators, casts, settings, catalog relations, views, protocol messages, modules
      and programs. Keep syntax variants and platform restrictions visible. The [inventories](manual/README.md) flag
      prose candidates. Confirm their meaning and the suggested prerequisites as each topic is developed.
- [x] Audit all 530 exercises, six projects and ten browser rehearsals by ID. Include the offline migration, terminal
      scripts and source tours. Run existing checks and map each objective to its strongest evidence. Link equivalent
      browser and terminal runs once. Extend a weak fixture or grader before creating another exercise. See the
      [course evidence audit](audit/README.md) for the current checks and remaining gaps.
- [x] Track version, prerequisites, section, existing IDs, missing skill, exercise, test, evidence and reviewer per
      entry. Distinguish missing, explained, guided, independently passed and blocked. Record explicit version
      exclusions with sources. Keep optional third-party dependencies separate from bundled features. See the
      [coverage ledger](manual/LEDGER.md) for links from all 623 objectives on both releases and the review rules.
- [x] Publish counts by version and section with independently passed entries over applicable entries. Fail checks for
      omitted manual entries, duplicate IDs, broken mappings, unsupported exclusions or passes without evidence. Diff
      the inventory on every minor update and before adding a major. Reopen changed behavior and rerun affected tests.
      See [current counts](manual/coverage.txt) and the [release comparison](manual/LEDGER.md#update-a-release).
- [ ] Give every practical task a prediction, reproducible fixture, worked example, failure case, hint-free variant,
      hidden checks and reset. Save version, seed, commands, before/after evidence, explanation and cleanup. Test a
      valid alternative and a plausible wrong answer. Grade durable state and client behavior. Provide explanation
      prompts and review criteria for conceptual material such as history, conventions, terminology and design limits.
      The [SQL attempt export](README.md#save-a-sql-attempt) covers 393 tasks. The
      [concept record](README.md#save-a-decision-or-matching-attempt) covers 117 decisions and 19 matching sets. Check
      the remaining formats for equivalent evidence and reset support.
- [x] Provide a one-command disposable environment per topology with pinned versions, synthetic data, private networks,
      disposable secrets, bounded CPU, memory, disk and runtime. Keep host sockets, course data and real credentials out
      of labs. Test interruption, timeout, cleanup and a clean second run. Restrict destructive faults to positively
      identified, isolated copies with recoverable baselines. Repeat the
      [runner checks](audit/README.md#reproduce-from-the-repository-root) for each new topology.

## 2. Build and secure a cluster

- [x] Install packages and build from source. Initialize clusters with different locales, encodings and checksum
      choices. Connect with psql, create a database from a template, load a fixture and prove clean restart and
      shutdown. See the [package lab](fieldwork/operations.md#install-postgresql-packages), the
      [source build](fieldwork/operations.md#build-postgresql-from-source) and the
      [initialization lab](fieldwork/operations.md#initialize-a-cluster) for both pinned releases.
- [x] Trace settings through configuration includes, command line, ALTER SYSTEM, role, database and session overrides.
      Diagnose a rejected edit, verify reload versus restart through pg_settings and restore the baseline. See the
      [settings lab](fieldwork/operations.md#trace-settings-across-a-restart) for both pinned releases.
- [x] Configure sockets, listeners, TLS and ordered pg_hba.conf rules. Test local peer mapping, SCRAM, certificates,
      expired credentials and rejected clients. Rotate keys and verify reconnects. Map other authentication methods to
      isolated test providers and check provider failure. See the
      [local authentication lab](fieldwork/operations.md#authenticate-local-clients) and the
      [provider exercise](fieldwork/providers.md) for both pinned releases. LDAP bind and outage, Ident refusal, RADIUS
      timeout and PAM authentication, account and store failures have scripted tests. The [GSSAPI lab](fieldwork/gss.md)
      checks role mapping and cached tickets during KDC loss. The
      [18.7 OAuth lab](fieldwork/providers.md#trace-an-oauth-grant) checks HTTPS grants, audience, scope and provider
      loss. SSPI and BSD authentication are
      [optional reading](fieldwork/providers.md#optional-reading-for-other-platforms).
- [x] Separate owner, deployer, reader, writer and operator roles. Test membership, inheritance, default privileges,
      schema search paths, row security, ownership bypass and cross-tenant denials. Audit logs for leaked secrets. See
      the [five-role lab](fieldwork/operations.md#separate-five-roles) for both pinned releases.
- [x] Exercise psql scripting, variable quoting, error exits, transactions, help and output formats. For every remaining
      client and server program in Part VI, assign a safe invocation, expected output or exit status and misuse case.
      See the [psql scripting lab](fieldwork/operations.md#script-a-transfer-with-psql) and the
      [utility guide](fieldwork/utilities.md) for both pinned releases.

## 3. Close SQL, data modeling and portability gaps

- [x] Model orders, refunds and price history from ambiguous requirements. Compare normalized and denormalized designs.
      Enforce keys, NULL semantics, checks, exclusions, deferred constraints, identity and generated values. Verify
      invariants under competing writes and trace cascades before dropping a dependency. The
      [order lab](fieldwork/orders.md) checks competing prices and refund caps after both commit and rollback on both
      releases.
- [x] Compare ordinary, temporary, unlogged, inherited, partitioned and foreign tables. Test range, list and hash
      routing, default partitions, attach, detach and pruning. Check view updates, materialized refresh and
      dependencies. The [table lab](fieldwork/tables.md) compares all six designs across sessions and restarts on both
      pins. The [partition lab](fieldwork/partitions.md) checks routing, cutover and pruning on both pins. The
      [view lab](fieldwork/views.md) verifies filtered writes, refresh with readers and reversible dependency cascades
      on both pins.
- [x] Turn the SQL reference inventory into executable success and failure cases. Include lexical rules, quoting,
      precedence, three-valued logic, subqueries, joins, LATERAL, set and bag operations, grouping sets, window frames,
      recursive queries, cycle detection, data-changing CTEs, MERGE, upserts, RETURNING, cursors and COPY. The
      [SQL reference lab](fieldwork/reference.md) checks results and SQLSTATEs for all 183 command IDs on both pins.
      Coverage is per command. Individual forms still need review. Subscriptions stay offline and SECURITY LABEL uses a
      test provider without an access policy.
- [x] Build boundary fixtures for every type family. Include numeric precision, money, special floats, strings, binary
      and bit data, Boolean, dates and intervals, network, geometric, XML, UUID, enums, arrays, composites, domains,
      ranges, multiranges, object identifiers, snapshots, search and JSON types. Explain pseudo-type restrictions. The
      [type lab](fieldwork/types.md) and [checks](tests/types.sh) verify exact results and SQLSTATEs across every
      Chapter 8 family, including serial declarations, WAL positions and JSON paths, plus transaction snapshots on both
      pins.
- [x] Test each function and operator family with NULL, empty, malformed and boundary inputs. Include aggregates,
      ordered sets, set-returning functions, sequence gaps, system functions, overload resolution, implicit casts,
      polymorphism and common-type selection. Predict result types and SQLSTATEs. The
      [function lab](fieldwork/functions.md) and [checks](tests/functions.sh) cover examples from sections 9.1–9.31 on
      both pins, including a sequence gap after rollback and ordered-set aggregates. Five additional cases cover
      sections 10.2–10.5 and 36.2.5, including overloaded calls, assignment casts, polymorphic arrays, UNION and CASE.
- [x] Compare Unicode normalization, client conversion, ICU and libc sorting, case folding, collation versions, time
      zones, ambiguous timestamps and daylight-saving gaps. Verify an index and uniqueness after a locale change. The
      [locale lab](fieldwork/locale.md) and [checks](tests/locale.sh) verify both releases, including session rendering,
      explicit offsets and round trips through repeated and skipped local times.
- [x] Reconstruct a schema from information_schema and pg_catalog under two roles. Explain visibility differences. The
      [manifest lab](fieldwork/schema.md) and [checks](tests/schema.sh) verify both roles on both pins. Port a
      representative workload to a second SQL engine and classify keyword, syntax, behavior and limit differences
      against appendices A–D and K. Keep minimal failing examples. The [SQLite port](fieldwork/portability.md) and
      [checks](tests/portability.sh) compare two dispatch reports on both pins and reproduce all four differences.

## 4. Search and access paths

- [x] Compare B-tree, hash, GiST, SP-GiST, GIN and BRIN with suitable operators and data distributions. Test operator
      classes, multicolumn order, expressions, partial predicates, INCLUDE, uniqueness and index-only visibility.
      Confirm results against a scan and measure space and write cost. The [index lab](fieldwork/indexes.md) and
      [checks](tests/indexes.sh) compare both layouts, check uniqueness and track heap fetches across an update and
      vacuum in 26 scenarios across PostgreSQL 17.12 and 18.7.
- [x] Build multilingual full text search from parsers, dictionaries, configurations, tsvector and tsquery. Test
      stemming, stop words, phrases, ranking, highlighting and updates against a labeled corpus. Compare pg_trgm typo
      matching, precision and index size. The [search lab](fieldwork/search.md) and [checks](tests/search.sh) verify
      English and Spanish results before and after corrections in 24 scenarios across PostgreSQL 17.12 and 18.7.
- [x] Compare JSON, JSONB, SQL/JSON paths, JSON_TABLE and relational storage. Test missing keys versus JSON null,
      containment, updates, validation and competing GIN strategies with equivalent queries. The
      [shipment lab](fieldwork/json.md) and [checks](tests/json.sh) verify line reports and both indexed predicates
      against relational rows before and after corrections in 24 scenarios across PostgreSQL 17.12 and 18.7.

## 5. Transactions and server-side code

- [x] Script deterministic two-session schedules with barriers. Demonstrate isolation levels, statement and transaction
      snapshots, lost updates, write skew, predicate locks and serialization failure. Prove the repaired workflow
      preserves balances under retries. The [cash desk lab](fieldwork/isolation.md) and [checks](tests/isolation.sh)
      verify committed balances after both approved and declined retries in 16 scenarios across 17.12 and 18.7.
- [x] Reconstruct lock queues and deadlocks. Test table, row and advisory locks, NOWAIT, SKIP LOCKED, timeouts,
      cancellation, savepoints and stranded two-phase transactions. Resolve prepared work from a decision log. The
      [dispatch lab](fieldwork/locks.md) and [checks](tests/locks.sh) verify both wait graphs, a whole-transaction
      retry, late decisions and recovery across two databases on 17.12 and 18.7.
- [x] Compare SQL functions, procedures and PL/pgSQL blocks. Test dynamic identifiers, parameters, records, cursors,
      exceptions, diagnostics, transaction control, volatility, parallel safety and SECURITY DEFINER privileges. The
      [batch lab](fieldwork/routines.md) and [checks](tests/routines.sh) verify exact receipts, snapshot visibility,
      parallel plans and caller access in 22 scenarios across 17.12 and 18.7.
- [x] Trace rewrite rules, row and statement triggers, transition tables, deferred triggers and DDL event triggers.
      Check ordering, recursion, bulk changes and rollback. Test LISTEN and NOTIFY across commit and disconnect. The
      [dispatch alerts lab](fieldwork/triggers.md) and [checks](tests/triggers.sh) verify stored rows and live client
      replies across 24 scenarios on 17.12 and 18.7.
- [x] Implement one transformation in PL/Tcl, PL/Perl and PL/Python on isolated builds. Compare type conversion, errors,
      permissions and trusted-language boundaries with PL/pgSQL. The [dispatch charge lab](fieldwork/languages.md) and
      [checks](tests/languages.sh) verify stored fees, errors, role grants and file access in 20 scenarios across 17.12
      and 18.7.

## 6. Observe storage, processes and durability

- [x] Follow a query from connection through parse, rewrite, plan and execution using the
      [executor tour](fieldwork/executor.md). Correlate backend PIDs, background workers, checkpointer, writer, WAL
      processes and autovacuum with activity, waits, logs and operating-system samples. The [checks](tests/processes.sh)
      cover live rosters and query traces in 14 scenarios across 17.12 and 18.7.
- [x] Map a relation to tablespace, files, segments and main, free space, visibility and initialization forks where
      applicable. Compare inline, compressed and external TOAST values. Explain size changes after update and vacuum.
      The [receipt storage lab](fieldwork/storage.md) and [checks](tests/storage.sh) cover both pinned releases.
- [x] Use pageinspect to follow heap pages, line pointers, tuple headers, ctid, xmin and xmax across MVCC snapshots,
      rollback, HOT and non-HOT updates, pruning and freezing. Compare visibility map bits with heap fetches. The
      [parcel heap lab](fieldwork/heap.md) and [checks](tests/heap.sh) cover both pinned releases.
- [x] Force B-tree page splits and deduplication on separate fixtures. Inspect leaf links, posting lists, tree height
      and fillfactor effects before and after churn. Validate results and structure. The
      [ticket index lab](fieldwork/btree.md) and [checks](tests/btree.sh) compare both fixtures on both releases.
- [x] Use pg_buffercache to track shared buffers, dirty pages and eviction. Separate cache observations from OS reads.
      Observe checkpoints and compare WAL records and full-page images for first and subsequent writes with pg_waldump
      and pg_walinspect over recorded LSN ranges. Verify recovery after a controlled crash. The
      [stock lab](fieldwork/wal.md) and [checks](tests/wal.sh) verify replay and visibility on both releases.

## 7. Diagnose performance under load

- [x] Generate millions of skewed rows and reproducible read, write and mixed pgbench scripts. Sweep 5, 10, 25, 50, 100
      and 200 concurrent clients. Repeat cold and warm runs with documented cache conditions and warmup. Compute p50,
      p95 and p99 from transaction logs. Report throughput, errors, retries and the saturation point. The
      [load lab](fieldwork/load.md) and [checks](tests/load.sh) reconcile both worker logs and committed totals on both
      pins.
- [x] Isolate CPU, disk and lock bottlenecks. Correlate OS counters, wait events, pg_stat_io, pg_stat_statements,
      sampled auto_explain output and EXPLAIN ANALYZE buffers, WAL, estimates and loops. Reproduce a regression and
      verify the fix on held-out inputs with equal results and comparable load. See the
      [diagnosis lab](fieldwork/diagnose.md) and [checks](tests/diagnose.sh) on both pins.
- [x] Vary skew, statistics targets and extended statistics. Predict scan and join choices, sort and hash spills,
      partition pruning, generic versus custom prepared plans, JIT, GEQO and planned versus launched parallel workers.
      Measure each change independently and reverse it. The [planner lab](fieldwork/planner.md) and
      [checks](tests/planner.sh) verify executed plans and scalar results on both pins.
- [x] Budget shared_buffers, work_mem per operation and worker, maintenance memory and connections. Track peak usage,
      temporary files, heap and index bloat and vacuum progress during sustained churn. Set regression thresholds from
      repeated baselines and reject a faster change that loses writes or exceeds resource budgets. See the
      [budget lab](fieldwork/budget.md) and [checks](tests/budget.sh) on both pins.

## 8. Test client behavior under failure

Reuse the [physical replication lab](fieldwork/operations.md#physical-cutover-on-postgresql-17) for replica reads until
section 10.

- [x] Trace simple and extended protocol messages, startup, authentication, binding, text and binary formats,
      cancellation, errors, synchronization and COPY. Build libpq blocking, asynchronous and pipeline clients. Compare
      an ECPG program and exercise large-object streaming, permissions, rollback and orphan cleanup. See the
      [client lab](fieldwork/libpq.md) and [checks](tests/libpq.sh) on both pins.
- [x] Build a running Node.js service with HTTP requests, workers, migrations and a real PostgreSQL driver. Test
      parameter binding, numeric and timestamp round trips, transaction affinity, pool leaks and N+1 queries. Assert
      request-level query budgets, bounded queues, timeouts and an administrative connection reserve. See the
      [service lab](fieldwork/service.md) and [checks](tests/service.sh) on both pins.
- [x] Compare direct connections and PgBouncer session, transaction and statement modes. Test session settings,
      temporary tables, prepared statements, advisory locks and multi-statement transactions. Record supported behavior
      by version and configuration. Verify tenant isolation after connection reuse. See the
      [pooling lab](fieldwork/pooling.md) and [checks](tests/pooling.sh) on both pins.
- [x] Lose a commit acknowledgement and replay a request. Use idempotency keys and reconciliation to prove one durable
      effect. Bound whole-transaction retries with backoff and jitter. Distinguish transient failures from constraint
      violations and unknown outcomes. See the [booking replay lab](fieldwork/replay.md) and [checks](tests/replay.sh)
      on both pins.
- [x] Crash a transactional outbox publisher and queue consumers before and after delivery. Test competing claims, lease
      expiration, stale workers, redelivery, poison messages and deduplication. Reconcile every job and effect. See the
      [outbox lab](fieldwork/outbox.md) and [checks](tests/outbox.sh) on both pins.
- [x] Hold a long transaction, route a read to a stale replica and disconnect a slow streaming COPY consumer. Verify
      snapshot cleanup, read-after-write policy, backpressure, bounded memory and safe cancellation or resumption. See
      the [streaming lab](fieldwork/stream.md) and [checks](tests/stream.sh) on both pins.
- [x] Deploy old and new app versions together. Expand, dual-write, resume a batched backfill and compare values. Inject
      lock timeout and invalid concurrent index failures. Roll back the deployment under traffic and verify both
      versions before contracting the schema. See the
      [rollout rehearsal](fieldwork/operations.md#application-migrations) and [checks](tests/rollout.sh) on both pins.

## 9. Operate and recover a damaged service

- [x] Tune autovacuum per table. Track dead tuples, oldest snapshots, XID and multixact age, freeze progress and
      wraparound warnings with safe fixtures. Diagnose a pinned horizon and demonstrate recovery. Compare VACUUM,
      ANALYZE, CLUSTER, rewrites and concurrent reindexing for lock duration and reclaimed space. See the
      [maintenance lab](fieldwork/maintenance.md) and [checks](tests/maintenance.sh) on both pins.
- [x] Fill a quota-limited lab volume with table, temporary, log or WAL growth in separate runs. Identify the source,
      restore headroom safely, move a relation between tablespaces and verify restart. Test log rotation, retention,
      redaction, alert delivery and recovery of monitoring after an outage. See the
      [full volume lab](fieldwork/quota.md) and [checks](tests/quota.sh) on both pins.
- [x] Define recovery point and time objectives. Automate logical dumps, globals, base backups and continuous WAL
      archiving. Test encrypted off-site copies, independent key recovery and retention. Restore on clean storage and
      verify manifest, roles, grants, constraints, sequences, row digests and application reads. See the
      [backup rehearsal](fieldwork/operations.md#losing-the-order-server) and [checks](tests/backups.sh) on both pins.
- [x] Build a full plus incremental backup chain with WAL summaries. Reconstruct with pg_combinebackup and verify with
      pg_verifybackup and a real restore. Break a parent, backup file and WAL segment separately. Identify the last
      reachable target and prove alerts fire before retention removes a required dependency. See the
      [incremental backup lab](fieldwork/incremental.md) and [checks](tests/incremental.sh) on both pins.
- [x] Run independent recoveries for a dropped table with dependents, TRUNCATE, bad UPDATE, mass deletion already
      replayed on replicas and a dropped database. Restore to a separate cluster just before each event. Merge only
      intended repairs, reconcile later valid writes and measure actual loss and elapsed time against both objectives.
      See the [point-in-time lab](fieldwork/pitr.md) and [checks](tests/pitr.sh) on both pins.
- [x] Supply separate index and heap corruption fixtures on offline disposable copies. Compare amcheck, pg_amcheck and
      checksum evidence. Distinguish when rebuilding an index suffices from when to restore data. Recheck structural
      integrity and application invariants after repair. See the [physical integrity lab](fieldwork/integrity.md) and
      [checks](tests/integrity.sh) on both pins.

## 10. Replication and high availability

- [x] Compare asynchronous and synchronous physical replication, quorum choices, commit latency and acknowledged writes
      after failure. Introduce cascading lag, hot standby query cancellations and feedback-induced bloat. Verify replay
      positions and route freshness-sensitive reads. See the [replication lab](fieldwork/quorum.md) and
      [checks](tests/quorum.sh) on both pins.
- [x] Stall physical and logical slots on capped volumes. Measure WAL retention, catalog horizons and disk forecasts.
      Test warning thresholds, invalidation and consumer rebuild. Prove continuity or quantify the gap. See the
      [slot lab](fieldwork/slots.md) and [checks](tests/slots.sh) on both pins.
- [x] Build a logical decoding CDC consumer. Persist offsets and replication origins, restart mid-transaction and
      reconcile duplicates. Test publications, row filters, column lists, partition routing, replica identity, schema
      drift, conflicting writes, initial copy and sequence handling. Verify subscriber convergence. See the
      [CDC lab](fieldwork/cdc.md) and [checks](tests/cdc.sh) on both pins.
- [x] Simulate a network partition with a split-brain risk. Prove fencing before promotion and a single writable
      endpoint after reconnection. Compare timelines, use pg_rewind when prerequisites hold and rehearse a full reseed
      otherwise. Reconcile the client ledger. See the [fencing lab](fieldwork/fence.md) and [checks](tests/fence.sh) on
      both pins.
- [x] Repeat with Patroni and a disposable consensus store. Lose a leader, minority and quorum independently. Check
      routing, fencing, failover time, client retries and clean rejoin against the manual procedure. See the
      [Patroni lab](fieldwork/patroni.md) and [checks](tests/patroni.sh) on both pins.

## 11. Move and upgrade a live database

- [x] Extend the [server moves](fieldwork/operations.md#moving-between-servers) with ongoing application traffic.
      Compare offline restore, same-major physical cutover, cross-major logical migration and pg_upgrade. Include
      extensions, collations, statistics, sequences and lag. Verify a tested rollback after writes resume. See the
      [cutover lab](fieldwork/cutover.md) and [checks](tests/cutover.sh).
- [x] Apply a minor patch and rehearse a 17 → 18 upgrade on restored copies. Review release notes and obsolete features,
      compare plans and driver behavior, and prove fallback with application canaries. Test 18-specific behavior such as
      virtual generated columns against explicit 17 alternatives. See the [upgrade rehearsal](fieldwork/patch.md) and
      [checks](tests/patch.sh).
- [x] Map each runbook to a managed service. Identify restricted operations, provider responsibilities and escalation
      points. Demonstrate backup export, monitoring and a recovery decision using a simulated provider incident. See the
      [RDS lab](fieldwork/managed.md) and [checks](tests/managed.sh).

## 12. Explore extensions and specialized workloads

- [x] Inventory all bundled modules and programs in appendices F and G. Give each an installation or build check,
      permission test, use case, failure and removal exercise. Classify external projects separately by supported
      version.
- [x] Add optional PostGIS spatial queries and pgvector nearest-neighbor search. Validate distances, coordinate systems
      and index usage. Measure approximate recall against exact results with latency and storage budgets.
- [x] Use postgres_fdw to compare pushed and local joins, remote credentials, transaction behavior and network failures.
      Test a second foreign source and reconcile partial outcomes. See the [receipt lab](fieldwork/fdw.md).
- [x] Build an optional time series workload with late arrivals, partition rotation, gap filling, retention and rollups.
      Compare pg_cron with an external scheduler after missed and overlapping runs. Verify Unicode input, JSONB metadata
      and search results survive archive and reload. See the [meter lab](fieldwork/series.md).

## 13. Develop extensions and contribute upstream

- [x] Build a versioned C extension with PGXS, control files, upgrade scripts and regression tests. Cover memory
      contexts, SPI, error cleanup, types, operators, casts, aggregates, planner support and privileges. Test upgrade,
      dependent objects and removal on both majors. See the [parcel counter](fieldwork/pgxs.md).
- [x] Create separate minimal examples for a procedural language handler, background worker, logical decoding output
      plugin and archive module. Exercise shutdown and failure paths. Add an OAuth validator module on 18 and test
      rejection using synthetic identities. See [server modules](fieldwork/modules.md).
- [x] Trace and instrument one callback path each for a foreign data wrapper, table sampler, custom scan provider, table
      access method and index access method. Compare with built-in implementations. Demonstrate extension WAL logging
      and replay in a disposable debug build. See [scan callbacks and WAL](fieldwork/callbacks.md).
- [x] Trace catalog declarations through initialization and inspect planner selectivity calculations. Follow a backend
      with a debugger. Decode a backup manifest and compare findings with a verifier. See the
      [backend trace](fieldwork/internals.md).
- [x] Use the source repository, coding conventions, native language support and documentation build. Produce a minimal
      bug report, failing test, patch, documentation change and review response. Run regression, isolation and TAP tests
      and explain platform differences. Check glossary, acronyms, color output and reference links. See the
      [upstream review](fieldwork/upstream.md).

## 14. Run the Incident Room

- [x] Author 20–30 blind incidents drawn from the preceding systems. Include slow queries, blocked deploys, stale reads,
      duplicate jobs, failed restores, disk pressure, access failures and compound faults. Randomize data, timing and
      symptoms with replayable seeds. Give learners only a service brief, dashboards, logs and permitted tools. See the
      [Incident Room](fieldwork/incidents.md).
- [x] Validate each seed with a known repair, a tempting incomplete fix and a clean control. Grade resulting state,
      durable writes, availability, latency, permissions and recovery budgets from independent probes. Reject data loss
      masked by a healthy endpoint. Preserve timelines and replay failures before revealing the diagnosis.
- [x] Require triage, containment, recovery, stakeholder updates, a postmortem and a prevention test. Supply a rubric
      for later human review of tradeoffs and escalation decisions. Provide an unseen seed for a repeat without hints.

## 15. Assess independent production readiness

- [x] Hand over an unfamiliar working application with millions of rows, concurrent traffic, hidden invariants and
      agreed correctness, latency and recovery budgets. Require a baseline, performance fix, compatible migration,
      injected outage, recovery and deployment rollback while clients continue writing. See the
      [turnstile capstone](fieldwork/capstone.md).
- [x] Compare the final database with an independent request ledger. Verify permissions, constraints, duplicate effects,
      tail latency, throughput, data loss, downtime and rollback compatibility. Repeat from clean infrastructure with a
      changed workload. Prepare a [rubric](fieldwork/capstone.md#reviewer-rubric) for human evaluation of the diagnosis,
      runbook, evidence and handoff.
- [x] Publish the [final coverage report and unresolved gaps](manual/LEDGER.md#coverage-and-gaps-by-major) for each
      major. Keep the capstone result separate from manual coverage. Claim complete core coverage only when every
      applicable entry has independent evidence and all exclusions have been reviewed.
