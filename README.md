# PostgreSQL query workshop

## What you will be able to do

Given a feature request such as “show each customer’s most recent paid order,” define exactly which rows belong in the result, write SQL a teammate can review, measure its behavior on representative data, and defend a change with evidence. The final assessment gives you an unfamiliar workload so you can test whether those skills transfer.

This repository starts with the curriculum and application plan. The course is self-paced. Each core module has a challenge you can attempt first. A pass unlocks the next module and keeps the worked examples available for review. The focus is query engineering, with database internals and operations taught where they explain query behavior.

## Learning roadmap

This route assumes intermediate SQL experience from MariaDB and school coursework. Use familiar SELECT, JOIN and GROUP BY exercises as a placement check. If you can explain the grain and pass the edge cases, move directly to the PostgreSQL bridge. There, rewrite a familiar report with FILTER, compare DISTINCT ON with row_number() for latest-per-group selection, and inspect how PostgreSQL sorts NULLs. Each tuning module pairs a selective API request with a broad analytical report on the same schema.

| Module | Focus | Practical checkpoint |
| --- | --- | --- |
| 1 | Schema exploration, types, keys, constraints, NULL, filtering, ordering and limits | Explore a shop database. Count orders and the customers who placed them. Return a deterministic latest page when timestamps tie. |
| 2 | Clean SQL and result contracts | State what one output row represents. Refactor a billing report with explicit columns, meaningful aliases, qualified names, and named steps. Review it against examples with missing values and boundary dates. |
| 3 | Join cardinality, outer joins, semi-joins and anti-joins | Fix revenue doubled by joining order items and multiple payments. Show the intermediate counts, preserve unpaid orders where required, and explain why the fix works. |
| 4 | Aggregation, windows, subqueries, CTEs and set operations | Write a monthly revenue report and a top-three-per-customer query. Specify tie handling, window frames, and which months appear when there is no activity. |
| 5 | Table measurements, selectivity and repeatable baselines | Inventory exact and approximate table counts, table and index size, and frequent versus rare values. Record baseline plans and timings for two customer segments. |
| 6 | Reading execution plans | Trace a plan from its scans through joins, aggregates and sorts. Identify the first material estimate error, repeated work, and any temporary I/O. Predict how changing one parameter affects the plan, then run it. |
| 7 | B-tree indexes, multicolumn order, partial, expression and covering indexes | Design an index for a filtered, ordered API request. Test common and rare parameters. Measure index size and batch insert cost before deciding to keep it. |
| 8 | Query rewrites and access patterns | Compare a date expression with a range predicate, offset with keyset pagination, and a correlated lookup with a set-based alternative. Verify semantics and measure where each approach wins. |
| 9 | Statistics, skew and growth | Grow and skew a dataset. Examine column statistics, run ANALYZE, then test extended statistics on correlated filters. Explain an estimate that improves and one that remains difficult. |
| 10 | Writes, MVCC, isolation, locks and maintenance | Use two sessions to reproduce a blocked order update. Identify the blocker, shorten the transaction, and observe how updates, vacuum and visibility affect reads. |
| 11 | Workload diagnosis | Rank statements over a measured interval by total execution time and calls. Investigate a frequent cheap query and a rare slow one. Use a client latency sample and active-session evidence to prioritize a fix. |
| 12 | Independent capstone and review | Investigate a slow merchant dashboard with a correctness bug and a write-heavy endpoint sharing its tables. Submit corrected SQL, reproducible measurements, before/after plans, trade-offs and a rollback decision. |

## Advanced studios

After the core, choose a studio by the question you want to answer. Each opens with a challenge and ends with a fresh dataset or parameter distribution. Work through all of them for breadth, or jump directly to a gap identified by your capstone.

| Studio | Investigation | Evidence to produce |
| --- | --- | --- |
| Relational and temporal design | Model subscriptions, currencies, time zones and effective dates. Compare constraints, generated columns, normalization and precomputed summaries. | A migration and queries that handle an overlapping subscription, a daylight-saving boundary and a refund. |
| Analytical SQL | Build cohorts, retention, gaps and islands, rolling windows, grouping sets and a recursive hierarchy. | A report with hand-verified denominators, missing periods and frame boundaries. |
| PostgreSQL data types and search | Query JSONB, arrays, ranges, full-text documents and trigram matches. Compare relational fields and specialized indexes. | An access-method comparison covering GIN, GiST and B-tree with representative operators, index size and update cost. |
| High-volume event data | Partition by time, inspect pruning, compare BRIN with B-tree, and vary physical row order. | Plans for recent and historical ranges, a retention procedure and a documented scale where partitioning pays off. |
| Planner internals | Investigate generic and custom prepared plans, correlation, join ordering, parallel workers, sort spills and hash batches. | A parameter matrix and a diagnosis that survives a change in data distribution. |
| Application access patterns | Compare N+1 requests, batching, prepared statements, streaming, keyset cursors and pooling. | Endpoint benchmarks with round trips, response size, server time and client percentiles measured separately. |
| Write-intensive systems | Explore HOT updates, fillfactor, WAL, autovacuum, COPY, upserts and lock-aware migrations. | A repeatable ingest benchmark and a migration rehearsal under concurrent reads and writes. |
| Transaction correctness | Reproduce write skew, deadlocks and serialization failures in coordinated sessions. | A timeline, an invariant check and a bounded retry strategy tested under contention. |
| Reusable SQL and permission boundaries | Design views, materialized views, functions, triggers, roles and row-level security for a multi-tenant report. | Tests for tenant isolation and freshness plus plans under the actual application role. |
| Operational depth | Investigate replica lag, long transactions, connection saturation and stale statistics. Rehearse a backup and restore of the lab. | An incident report that separates database wait time from query work and verifies restored data with a known workload. |

Apply each studio to a second domain such as ticketing or telemetry. The final portfolio should include a query review, an API tuning investigation, an analytical report and a concurrency incident with enough evidence for a teammate to reproduce each conclusion.

## A lab you will encounter early

**Ticket.** A merchant sees 127 paid orders in a report. The orders table contains 100 paid orders. Can both numbers be explained? The fixtures include split payments, an unpaid order, and two orders with the same total.

1. Predict how many rows a join from paid orders to their payments can produce. Write down the intended grain of the report.
2. Run this against the proposed shop schema. A payment row and an order are different units of measurement.

   ~~~sql
   SELECT
       count(*) AS joined_rows,
       count(DISTINCT o.id) AS represented_orders
   FROM orders AS o
   JOIN payments AS p ON p.order_id = o.id
   WHERE o.status = 'paid';
   ~~~

3. Count paid orders directly. Find IDs that appear more than once after the join and check for paid orders with no matching payment. Equal totals alone cannot establish that the same orders are present.
4. Return one row per paid order and its total captured payment amount, including zero when there are no captures. The grader checks IDs and amounts on a second dataset. A blanket DISTINCT or a sum of distinct amounts can hide a defect.
5. In module 6, revisit the same SQL on a larger fixture. Predict the largest intermediate result, inspect actual rows and loops, and compare a rewrite that aggregates payments before joining. Record whether the extra aggregation helps for one merchant and for all merchants.

## What to measure

| Question | Instrument | Interpretation |
| --- | --- | --- |
| How big is this table? | SELECT count(*) FROM orders for an exact count visible to the current snapshot. Use pg_stat_user_tables.n_live_tup for a quick estimate per table. | Record schema, table and observation time. A database contains many relations. Define which ones belong in an inventory and avoid double counting partitions. |
| Did I return the right rows? | Compare expected and actual results in both directions with EXCEPT ALL on fixed fixtures. Check order separately when the contract requires it. | Counts catch missing or extra volume. Comparing values and multiplicities also catches a wrong row replacing a right one. |
| Where did the work happen? | EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) on a lab SELECT | Compare estimated and actual rows per invocation. Multiply actual rows by loops to estimate total node output. Follow buffer hits, reads and temporary blocks. Parent buffer totals include child work. |
| Did users see an improvement? | Repeated client timings plus planning and execution times from the server | Hold seed, parameters, concurrency and cache conditions steady. Compare median and tail latency over enough runs, recording the sample size. Planner cost has its own units. |
| Is the change worth keeping? | Interval deltas from pg_stat_statements, relation and index sizes, and a repeatable write workload | Compare calls and total execution time alongside latency, storage and write cost. A faster read can have a measurable price elsewhere. |

EXPLAIN ANALYZE executes the statement. The proposed app will run write exercises on disposable fixtures. A shared-buffer read may still be served by the operating system cache. The plan viewer should preserve this distinction. [Using EXPLAIN](https://www.postgresql.org/docs/current/using-explain.html)

The statistics labs will distinguish current activity from cumulative counters and record the sampling interval and resets when comparing snapshots. The lab database will preload pg_stat_statements and enable its extension. [Monitoring statistics](https://www.postgresql.org/docs/current/monitoring-stats.html) · [pg_stat_statements](https://www.postgresql.org/docs/current/pgstatstatements.html)

## Interactive course design

**Learner experience.** Start with a short placement lab covering a join, a count and a plan. Each lesson opens with a business question, a schema explorer with sample rows, and a SQL editor. Predict an outcome, run SQL, inspect results, and submit. Feedback shows a concrete failing case and offers progressive hints. After a successful submission, compare a worked solution with your own and explain one design choice. A saved notebook retains SQL, parameters, plans and reflections for later review.

**Practice environment.** The proposed first release is a single-user local browser app with a small API and a real PostgreSQL instance through Docker Compose. Use a pinned PostgreSQL major version chosen for the learner’s target. Keep progress separate from the resettable exercise database. Use deterministic seeds, a tiny hand-checkable fixture, a larger skewed fixture for plans, and independent sessions for concurrency labs. Give the runner lesson-scoped privileges, cancellation, timeouts and a result display limit. The grader compares complete results independently of the display limit.

**Assessment.** Correctness is a prerequisite for performance credit. Check duplicates, ties, NULLs, empty groups and boundary values with hidden fixtures. Review readability using a short rubric covering grain, naming and clarity. For tuning, evaluate the learner’s diagnosis, repeated measurements and trade-off explanation. Different machines and data distributions can legitimately select different plans.

## Implementation milestones

| Delivery | Acceptance check |
| --- | --- |
| 1. One complete lesson | Start locally, open the paid-orders ticket, run SQL, receive a counterexample, fix it, save progress, and reset data without losing the submission. |
| 2. Foundations and clean SQL | Complete modules 1–4 through the editor. Equivalent solutions pass hidden fixtures. Placement and review link to the relevant exercises. |
| 3. Performance workbench | Switch data scale, inspect a real plan tree, and compare two saved runs with the same parameters. Complete the count, indexing, rewrite and statistics labs. |
| 4. Operational labs and capstone | Run two independent sessions, inspect blocking, compare workload snapshots, and export a final investigation with SQL and evidence. |

After milestone 4, deliver the advanced studios in independent packs. Each pack needs a reproducible fixture, a guided investigation, a transfer challenge and a worked review.

The proposed first build is milestone 1. It tests the learning loop and the grading model before the full lesson library is authored.
