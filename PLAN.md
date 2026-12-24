# PostgreSQL 17 course expansion

## Handoff

Build on the Night Market Ledger so an intermediate SQL learner can design, query, change, troubleshoot and operate a
PostgreSQL database independently. The learner already knows some MariaDB and wants fluency in core PostgreSQL. Keep the
market story, real database, two sessions, casebook and offline UI. Exclude extension-specific coursework. The existing
lab uses `pg_stat_statements` for instrumentation. No new lesson should require installing an extension.

**Current status.** All five milestones have shipped. The course has 505 exercises across 12 areas, including the
original 410-exercise budget. The six projects and separate fieldwork are additional. See the delivery log for
assessment types and remaining gaps. The counts below are proposed planning targets. A topic earns coverage when a
learner solves a problem and gets meaningful feedback.

Read [AGENTS.md](AGENTS.md) before committing. Keep each logical change in its own commit. Preserve existing quest IDs,
saved progress, drafts and lab data. Use disposable databases for testing.

## Starting point

The [course index](content/course.json5) contains 28 quests across 12 campaign entries, six internals investigations and
ten studios. Eleven check query results and 17 are guided investigations. The
[README roadmap](README.md#learning-roadmap) describes several exercises that have yet to be implemented. Audit the
playable tasks before counting any topic as complete.

- The result grader checks column names, duplicate counts, values and requested ordering against visible and hidden
  data. Retain support for equivalent SQL.
- Investigations check statement patterns, sometimes session order and SQLSTATE, plus a 20-character note. This verifies
  participation. It cannot tell whether the learner understood the outcome.
- The current capstone reuses merchants, orders and payments. Keep it as a campaign checkpoint. Reserve final assessment
  for unfamiliar schemas and workloads.
- Existing [benchmark](fieldwork/benchmark.sh), [recovery](fieldwork/recovery.sh) and [executor](fieldwork/executor.md)
  activities are useful foundations. Give each a prediction, a measurable result and an independent follow-up.

## Milestone 1 — Ship ten independent SQL challenges

Use the existing result grader and market tables. Add a Practice track with two acts of five quests in
[course.json5](content/course.json5). Keep the current opening quest first. Add one compact JSON5 file per task in
`content/practice/`. Follow [first-three.json5](content/campaign/first-three.json5) for the shape of a result quest.

| Proposed ID        | Learner task                                                                                                             | Counterexample the tests must catch                                |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------ |
| `anonymous-orders` | Count identified and anonymous paid orders by merchant, including empty merchants.                                       | A padded outer-join row counted as an anonymous order              |
| `unpaid-customers` | List registered customers who have never placed a paid order.                                                            | A NULL customer ID poisoning `NOT IN`                              |
| `capture-gaps`     | Find paid orders with no captured payment.                                                                               | A pending or failed payment treated as a capture                   |
| `safe-ratios`      | Compute the paid share of all orders for each merchant, with NULL for no orders.                                         | Integer division, a zero denominator or a lost merchant            |
| `march-boundary`   | Return February 2025 orders by UTC calendar month.                                                                       | An order at exactly midnight on March 1                            |
| `latest-capture`   | Return the highest-ID captured payment per order.                                                                        | A higher-ID failed payment or an amount taken from a different row |
| `repeat-buyers`    | Find identified customers who bought from two or more merchants.                                                         | Two orders from the same merchant                                  |
| `daily-gaps`       | Produce a daily paid-order count for a fixed week, including empty days.                                                 | Missing dates or counting an outer-join placeholder                |
| `running-balance`  | Compute a merchant’s running paid total in timestamp and ID order.                                                       | Tied timestamps sharing a cumulative total                         |
| `reconcile-lines`  | Find paid orders where the sum of quantity times unit price differs from the booked total. Define missing lines as zero. | Dropped orders or equal line values collapsed by `DISTINCT`        |

- [x] Define exact output names, row meaning, sorting, rounding and NULL behavior. Give each task a starter for
      inspecting data, two progressive hints, a worked answer and an explanation of a likely wrong answer.
- [x] Check [seed.sql](db/seed.sql) and [hidden.sql](db/hidden.sql) for each counterexample. Add deterministic cases
      where needed. For example, ensure the test set contains a customer with no paid orders and a payment whose highest
      ID is a failure. Recheck the original quests after changing shared data.
- [x] Replace the fixed 28 and 11 assertions in [smoke.ts](tests/smoke.ts) with checks against the loaded index and
      expected IDs and modes. Keep independent regression checks for the original quests. Remove reliance on the first
      array position in [browser.spec.ts](tests/browser.spec.ts) by selecting the opening quest by ID.
- [x] Exercise every new solution and one plausible wrong answer per task against PostgreSQL. Include a wrong answer
      that passes visible data and fails hidden data. Verify an equivalent alternative passes.
- [x] Check the Practice track label, navigation, draft persistence, hints, submission feedback and completion after a
      restart. Update learner-facing counts in [COURSE.md](COURSE.md) and [README.md](README.md).

**Exit check.** With only these additions, the app has 38 quests, including 21 result challenges. All original quests
still load and grade. The ten tasks count toward the practice targets below.

## Practice budget

Aim for **410 distinct exercises in total**, plus six projects. Count existing quests once under their main skill.
Assign each new exercise one primary area and optional secondary skills. A walkthrough step, a parameter change and a
second solution to the same prompt do not earn extra counts.

| Area                               |  Target | Topics to implement and revisit                                                                                                                                                                                       |
| ---------------------------------- | ------: | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| SQL fundamentals                   |      40 | Identifiers, literals, casts, operator precedence, three-valued logic, `IS DISTINCT FROM`, conditional expressions, NULL ordering, deterministic pagination                                                           |
| Joins and set operations           |      40 | Inner, outer, self and cross joins, fan-out, correlated subqueries, semi/anti-joins, `ANY`, `ALL`, `LATERAL`, `UNION`, `INTERSECT`, `EXCEPT` and duplicate-preserving variants                                        |
| Aggregation and analytical SQL     |      45 | `FILTER`, ordered aggregates, `HAVING`, grouping sets, rollups, cubes, ranking, offsets, window frames, percentiles, cohorts, gaps and islands                                                                        |
| Advanced queries                   |      30 | `DISTINCT ON`, set-returning functions, series, CTE materialization, recursive hierarchies, cycle handling, sessionization, keyset pagination                                                                         |
| Types, functions and operators     |      45 | Precision, overflow, text, regex, collations, timestamps, intervals, DST, UUID, binary, arrays, JSONB, SQL/JSON, ranges, multiranges, enums, domains, composites, network types, built-in full-text search            |
| Modeling and DDL                   |      30 | Normalization, schemas, keys, constraints, exclusions, deferral, referential actions, sequences, identity and generated columns, views, materialized views, temporary and unlogged tables, dependencies, partitioning |
| Writes and migrations              |      30 | `INSERT … SELECT`, `UPDATE … FROM`, `DELETE … USING`, `RETURNING`, upserts, `MERGE`, writable CTEs, `COPY`, staging, deduplication, backfills and rollback                                                            |
| Server programming                 |      30 | SQL functions, PL/pgSQL, procedures, variables, control flow, set returns, exceptions, dynamic SQL, volatility, execution privileges, triggers, transition tables, cursors, `LISTEN` and `NOTIFY`                     |
| Plans and indexes                  |      35 | B-tree, Hash, GIN, GiST, SP-GiST, BRIN, operator classes, partial, expression and covering indexes, join strategies, bitmap scans, statistics, parallelism, spills, prepared plans and index maintenance              |
| Transactions and concurrency       |      25 | Savepoints, isolation, snapshots, row and table locks, deadlocks, advisory locks, `SKIP LOCKED`, write skew, bounded retries and invariant checks                                                                     |
| Internals, security and operations |      30 | Heap pages, TOAST, HOT, visibility, freezing, autovacuum, buffers, WAL, checkpoints, roles, ownership, grants, RLS, authentication, catalogs, monitoring, psql, backups, recovery and replication                     |
| Mixed independent challenges       |      30 | Unseen schemas, ambiguous requirements, broken reports, migration reviews, workload diagnosis and delayed retests                                                                                                     |
| **Total**                          | **410** | **Exclude capstones from this count.**                                                                                                                                                                                |

## Milestone 2 — Build repetition and independent assessment

- [x] Map existing and new exercises to the table above. Track the primary skill, difficulty, prerequisites and
      assessment type. Identify skills that appear only in hints or reviews.
- [x] For each major skill, progress from a worked example to focused practice, debugging a wrong answer, an unaided
      problem and a later mixed problem on a different dataset. Let experienced learners start with the unaided problem.
- [x] Add practice filters for skill, difficulty and unfinished work before the quest log becomes hard to navigate. Keep
      IDs stable when rearranging chapters. Let learners review assisted solves separately and retry from a blank editor
      without deleting their notes.
- [x] Introduce a second dataset for ticketing. Select the dataset consistently for the learner lab, visible grader,
      hidden grader, reset and scale operations. Keep the market dataset as the default for old quests.
- [x] Expand the first five areas of the practice budget. Include exercises where a familiar MariaDB assumption causes a
      wrong PostgreSQL result. Require deterministic results wherever ordering matters.

**Exit check.** A learner can study a skill, return to it later and solve an unfamiliar variant without a query
scaffold. A ticketing reset leaves the market lab and saved progress intact.

## Milestone 3 — Grade database changes and server programs

- [x] Add a separate assessment path for writes and DDL. Run submissions under restricted roles against fresh isolated
      fixtures. Check resulting rows, catalog properties, permitted changes, expected failures and repeat execution.
      Clean up after success, failure and timeout.
- [x] Start with a migration that adds a constraint to dirty data. Test an existing row, an invalid future insert and a
      valid future insert. Reject a solution that deletes unrelated data or merely prints the desired result.
- [x] Add empty-schema design tasks and realistic migrations. Include a staged import, a replayed batch, concurrent
      writes during a backfill and a rollback rehearsal.
- [x] Add function, procedure and trigger exercises with behavioral tests for NULLs, multiple affected rows, exceptions
      and transaction rollback. Check function signatures and privileges when relevant.
- [x] Review [server/sql.ts](server/sql.ts) before adding statement types. Keep the shared editor restricted. Use
      disposable fieldwork clusters for privileged administration, role management, file access and exercises that need
      capabilities outside the editor.

**Exit check.** Two different correct implementations pass. A query that imitates the result, a partial migration and an
implementation that violates an invariant fail with specific feedback. Failed submissions cannot affect another quest or
grader.

## Milestone 4 — Deepen performance, concurrency and operations

- [x] Pair selective lookups with broad reports on small and skewed data. Compare estimates, actual rows, loops,
      buffers, temporary I/O, index size and write cost. Verify equivalent results before comparing performance. Avoid
      fixed timing thresholds or requiring a single plan shape.
- [x] Add a real blocked wait alongside the current `NOWAIT` exercise. Coordinate sessions with observable checkpoints.
      Test deadlocks, queues, savepoints and serialization retries using SQLSTATE and the final business invariant.
- [x] Extend internals labs with predictions and measured outcomes for old snapshots, vacuum, freezing, WAL and
      checkpoints. Use the existing recovery script, then have the learner restore a different known point and verify
      the surviving records.
- [x] Test grants and row security under separate application roles. Cover default privileges, ownership and
      `search_path`. Include denied reads and writes.
- [x] Add disposable fieldwork for psql, logical dump and restore, physical backup, replication lag, failover and
      connection pressure. Document setup, teardown and the evidence to collect.
- [x] Replace note-length-only assessment with structured observations where possible. Use a review rubric for
      explanations that require human judgment. Show which parts are automatically verified.

**Exit check.** The learner can diagnose an unfamiliar slow query, reproduce a contention problem, explain the evidence
and demonstrate a safe recovery. Lab cleanup succeeds even after an expected error.

## Milestone 5 — Assess transfer with six independent projects

Start each project with requirements, sample records and acceptance tests. Let the learner choose the schema and
approach where appropriate. Keep worked solutions out of the initial prompt. Change the data distribution or introduce a
new requirement after the first submission.

| Project                  | Evidence of independent work                                                                       |
| ------------------------ | -------------------------------------------------------------------------------------------------- |
| Banking ledger           | Balanced transfers, idempotent retries, concurrent updates and reconciliation after a failure      |
| Ticket reservations      | No double booking under competing requests, expiring holds and a repeatable concurrency test       |
| Analytics warehouse      | Cohorts, retention and rolling metrics checked against hand-calculated boundary cases              |
| Multi-tenant application | Role matrix, cross-tenant denial tests, audit history and an upgrade that preserves isolation      |
| Event ingestion          | Replay-safe imports, partition pruning, retention, measured write cost and a rollback plan         |
| Production incident      | Reproduction, blocker and plan evidence, tested remediation, restoration check and incident report |

**Completion standard.** On unseen data, the learner can write correct SQL from a blank editor, explain edge cases,
defend a schema, modify it safely and verify the outcome. Require correctness and data integrity before awarding
performance credit. Review trade-offs and failure recovery separately. Record assisted attempts and offer a fresh
independent retest.

## Implementation and verification checklist

- [x] Keep the authoring format compact. [server/course.ts](server/course.ts) resolves each include to
      `content/<lowercase track>/<id>.json5`. The filename supplies the ID. Track and act come from the index.
      Walkthrough steps default to session A and action `run`. Use unquoted keys and trailing commas.
- [x] Coordinate assessment changes across [contracts](shared/contracts.ts), [database](server/database.ts),
      [grading](server/grading.ts), [casebook](server/state.ts) and [quest UI](web/Quest.tsx). Keep older saved records
      readable.
- [x] Use Node.js 24 and the pnpm version pinned in [package.json](package.json). Run the following checks from the
      repository root for each completed milestone.

```sh
pnpm install --frozen-lockfile
pnpm test
pnpm lint
pnpm format:check
pnpm build
./tests/verify.sh
```

- [x] For UI changes, run `pnpm test:browser` after building with Chromium installed and `DATABASE_URL` pointing to a
      disposable PostgreSQL 17 database configured as described in the
      [development guide](README.md#workbench-and-development). Browser and integration tests rebuild schemas. Run them
      separately.
- [x] Check the learner-facing documentation against the actual graded tasks. Mark optional reading and future work
      clearly. Report delivered IDs, remaining gaps, commands run and any checks that could not run in the next handoff.

## Delivery log

1. All ten proposed Practice IDs shipped in the two acts above. The original 28 plus ten passed on PostgreSQL 17.
   Verified the frozen install, unit tests, lint, formatting, build, Compose replay and seven Chromium tests using Node
   24 and pnpm 12.21.0. Browser runs use the installed Chromium via CHROMIUM. Next, add skill paths and ticketing.
2. Drills delivered guest-label, neighbors, ordered-bag, next-page, ferry-list, null-audit, event-union, paid-median,
   first-event, berth-clash, priority-list, both-events, price-steps, top-two, local-days, ticket-fees, vacant-shows,
   seat-revenue, venue-tree and guest-tags. Each of the first five areas now has a practice sequence. The larger
   practice budget remains aspirational. Frozen install, unit, lint, formatting, build and Compose checks passed,
   including rejection of all five debugging starters. Next, assess isolated database changes.
3. Workshop adds stock-floor, bin-design and stock-import. See [changes](fieldwork/changes.md) for backfill and the
   three server programs. All six repository checks and eight Chromium tests passed, including the assisted retry. The
   reference programs and backfill ran in disposable clusters. Next, add measured operations fieldwork.
4. The [operations notebook](fieldwork/operations.md) covers performance, queues, isolation, recovery and roles.
   Replayed contention, operations, benchmark and both recovery points on PostgreSQL 17. The snapshot grader compares
   the six submitted counts with session A. Other explanations still need human review. All six repository checks and
   eight browser tests passed. Next, run the independent projects.
5. [Six independent commissions](fieldwork/projects/README.md) ship bank, tickets, analytics, tenants, events and
   incident. Tested both rounds of each against temporary implementations in fresh clusters. Human review remains
   required for design, performance, recovery and independence. The project harness records self-declared assistance.

The initial five milestones delivered 61 quests including the campaign checkpoint. The following expansions count each
quest once, excluding walkthrough steps, retries and projects.

The [production skills path](README.md#production-skills-path) adds rescue and rollout. Verified recovery of only the
deleted row, idempotent replay, lock timeout, concurrent writes, validation and rollback. The final run passed frozen
install, unit tests, lint, formatting, build, Compose integration and nine Chromium tests. No live course volumes were
used for verification.

## Practice expansion to 410 exercises

The first two expansion rounds added 142 exercises and then 57 analytical and advanced queries, bringing the committed
total to 260. The next round integrated 52 drafted reports and added 98 activities. The index in
[content/course.json5](content/course.json5) links each set to its primary skill. The first field of each row in
[the exercise sets](content/sets) is its stable ID.

| Primary area       | SQL results | Decisions | Changes | Investigations |   Total |
| ------------------ | ----------: | --------: | ------: | -------------: | ------: |
| Fundamentals       |          40 |         0 |       0 |              0 |      40 |
| Joins              |          40 |         0 |       0 |              0 |      40 |
| Analytics          |          45 |         0 |       0 |              0 |      45 |
| Advanced           |          30 |         0 |       0 |              0 |      30 |
| Types              |          45 |         0 |       0 |              0 |      45 |
| Modeling           |           0 |        26 |       2 |              2 |      30 |
| Writes             |           0 |         0 |      29 |              1 |      30 |
| Server programming |           0 |        30 |       0 |              0 |      30 |
| Plans              |           5 |        24 |       0 |              6 |      35 |
| Transactions       |           0 |        22 |       0 |              3 |      25 |
| Operations         |          10 |        15 |       0 |              5 |      30 |
| Mixed              |          30 |         0 |       0 |              0 |      30 |
| **Total**          |     **245** |   **117** |  **31** |         **17** | **410** |

The 52 reports cover types, catalogs and plan evidence. The 69 new decisions cover plans, operations and server
programming. The 29 mixed reports include 11 market tasks, eight theatre tasks and ten self-contained scenarios with
supplied rows. Six start with broken queries. Fixed examples can be answered with constants, so review the SQL before
treating these as evidence of transfer.

Each decision checks a selected answer and gives feedback on each alternative. The reasoning in case notes needs human
review. Use the [till commissions](fieldwork/changes.md) for executable server programs and the
[operations notebook](fieldwork/operations.md) for hands-on work. Structured checks for investigations remain a
priority. The production rehearsal backlog remains in [TODO.md](TODO.md).

Verification used Node 24 and pnpm 12.21.0. Frozen install, ten unit tests, lint, formatting, build, the isolated
PostgreSQL 17 replay and ten Chromium tests passed. The replay checked 293 SQL-based activities, all three options for
each of 117 decisions, six broken transfer starters and restart persistence. After the browser run, the tag position and
storage override reports gained stronger hidden checks and the full database replay passed again. The separate projects
and production rehearsals were outside this verification run.

## Server programming expansion

The 30 existing decisions now sit alongside [eight matching exercises](content/sets/program-matches.json5) and
[30 executable assignments](content/programs). This brings the area to 68 activities and the course to 448. Each
matching exercise counts once. The individual pairs, behavior checks and separate till commissions do not add to the
total.

| Programming assignments    | Count | Evidence                                                        |
| -------------------------- | ----: | --------------------------------------------------------------- |
| SQL functions              |     4 | Return values, types, NULL handling, boundaries and set results |
| PL/pgSQL control flow      |     7 | Branches, loops, exceptions, set returns and data changes       |
| Dynamic SQL and privileges |     4 | Quoted identifiers, bound values, volatility and grants         |
| Procedures                 |     5 | Multi-table changes, errors, replay and caller rollback         |
| Triggers                   |     5 | Changed rows, deletes, no-ops and statement transition tables   |
| Cursors                    |     2 | Cursor behavior and result ordering                             |
| Notifications              |     3 | Actual channel and payload delivery                             |

The [program grader](server/programs.ts) creates a database and restricted login per submission on the separate Compose
service. The main SQL workbench keeps its existing statement restrictions. Checks exercise behavior on fixed fixtures.
Review implementation choices such as locking strategy separately when they require concurrent sessions.

Verification used Node 24 and pnpm 12.21.0. The frozen install, 11 unit tests, lint, formatting, build, isolated Compose
replay and 12 Chromium tests passed. The browser suite covers partial matches, wrong submissions, successful retries and
persistence. The program suite now includes 136 checks across 30 assignments. Negative tests cover a missing routine,
rounding, volatility, grants, rollback-related state, trigger summaries, notification channels and statement timeout.
The replay also checks that disposable logins and databases are gone.

## Practice beyond server programming

The course now has 505 exercises. The 57 additions comprise 39 executable labs, 11 matching sets and seven operations
reports. Ten existing Mixed reports and 16 investigations gained stronger grading without changing their IDs or adding
to the count.

| Assessment         | Exercises |
| ------------------ | --------: |
| SQL results        |       252 |
| Decisions          |       117 |
| Changes            |        31 |
| Investigations     |        17 |
| Executable scripts |        69 |
| Matching sets      |        19 |

The 39 new scripts have 164 checks across Modeling (12 scripts), Plans (11), Transactions (8) and Operations (8). Checks
include constraint violations, catalog properties, JSON plans, concurrent transactions and replay after data changes.
Some index labs discourage sequential scans to test whether the index supports a path. Measure performance separately on
a representative workload.

All twelve skills include matching. The [transfer dataset](db/transfer) supplies visible and hidden rows for the ten
previously fixed reports and seven [production evidence reports](content/sets/incident-reports.json5). Each
investigation requires both recorded evidence and a conclusion or measured counts. Free-text explanations still need
review. The infrastructure work in [TODO.md](TODO.md) remains separate.

Verification passed with 14 unit tests, 13 Chromium tests, lint, formatting, the production build and an isolated
PostgreSQL 17 Compose replay of all 505 exercises. The replay includes wrong submissions and restart persistence.
