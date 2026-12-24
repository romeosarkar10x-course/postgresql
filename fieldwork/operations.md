# Operations notebook

Use Docker and the repository root. The commands create disposable PostgreSQL 17 clusters with local sockets only.
Containers remove their clusters on exit, including after a failed assertion. Keep terminal output outside the
container. Predict the outcome in Notes before each run. A script exit of zero verifies its assertions. Review
explanations separately.

## Throughput and storage

Run `docker compose --profile fieldwork run --rm benchmark`. Predict whether a partial B-tree helps both a selective
lookup and the whole report on each fixture. Compare output equality first. The script checks both outputs before
showing the indexed measurements. Record estimated and actual rows, loops, shared hits and reads, temporary blocks (zero
if omitted), index bytes, and WAL bytes for 50 rolled-back changes. Count work per loop. Explain why a scan can be
rational on a small table. Re-run with a covering candidate in a copy, preserving both output checks. Report variation
and maintenance cost before recommending it. No timing or plan shape earns credit by itself.

For the [executor investigation](executor.md), change the sort key to the unique receipt ID, create a matching B-tree
and repeat the ordered plan without disabling any scan. Predict and record the child row count for LIMIT 30. Explain
what would make a full sort preferable.

## A queue with two clerks

Run `./fieldwork/run.sh contention`. Predict which of two jobs SKIP LOCKED can claim while job 1 is locked. The script
waits until pg_blocking_pids identifies a blocker before releasing it. Save both PID pairs, the wait event, the
savepoint outcome and SQLSTATEs 40P01 and 40001. A deadlock victim can vary. A single retry must reconsider the entire
decision and leave one keeper on duty. In a copy, impose the same lock order on both workers. Replace the deadlock
assertion with a check that both commits succeed. Explain why skipping a busy job can starve it.

## Security, old snapshots and failover

Run `./fieldwork/run.sh operations`. First sketch who may see east and west receipts. Use the printed psql privilege
matrix to identify the owner, grants inherited by new tables and the row policy. Both roles must see only their sale,
fail to read a protected catalog and fail cross-tenant inserts with 42501. Explain the owner bypass and why pg_catalog
precedes the application schema. Repeat with a third tenant, testing a permitted insert and forbidden reassignment.

Predict the effect of a repeatable-read snapshot on VACUUM FREEZE. Compare the two verbose reports, old and current
totals, frozen transaction age, WAL distance and checkpoint position. WAL is cluster-wide. A single run cannot attribute
all bytes to one row. Repeat after releasing the snapshot earlier. Record why a checkpoint alone cannot release a
snapshot.

The run restores a custom dump to a new database and checks a tenant read. It also exhausts a role's one-connection
limit and verifies service after disconnect. Predict what a paused physical standby will read. Save its byte gap, the
primary flush target and the promoted rows. The script waits for replay, stops the old primary, promotes and writes.
Repeat with a larger insert burst and check the exact IDs after catch-up. Describe the data-loss window if promotion
happens before catch-up and how you would prevent two writable primaries.

## An independent recovery point

Before running `docker compose --profile fieldwork run --rm recovery`, predict the effect of an immediate stop with
receipt 2 uncommitted. Inspect the recovery log and compare the named close with the crash result. For a second run,
assume receipt 3 was accepted before a late boat and receipt 4 afterwards. Write down the surviving IDs before running
`docker compose --profile fieldwork run --rm -e TARGET=late_boat recovery`. The script checks exact membership after
promotion. Explain the difference between the uncommitted receipt and the committed receipt outside the recovery target.

## Review

For each exercise require an explicit prediction, a reproducible command, actual numeric or SQLSTATE evidence, an
explanation connecting that evidence to the mechanism and one independent change that tests the explanation. Revisit any
missing item. A faster run with different results fails the correctness check.
