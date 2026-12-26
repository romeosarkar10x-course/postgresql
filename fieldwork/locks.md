# Who is holding up dispatch?

Three clients share `jobs(id int PRIMARY KEY, units int NOT NULL)`. A holds an Access Share table lock. B requests
Access Exclusive, then C tries an ordinary count. Predict which clients wait and draw arrows from each waiter to its
immediate blockers. What will C see if the operator cancels B while A stays open?

## Harbour walkthrough

Write two views in a trusted SQL file. Return one row per direct edge in `waits(waiter,blocker)`, using the application
names A, B and C. Include queued blockers. For `recovery(gid,decision)`, return one row per prepared transaction in this
database with a recorded outcome in `decisions(gid text PRIMARY KEY, decision text NOT NULL)`. Outcomes are `commit` and
`rollback`. An absent record means wait for the coordinator. Ignore completed work. The [runner](locks.sh) executes your
plan in this disposable cluster. Cache the images once and run from the repository root.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-locks.sql << 'SQL'
CREATE VIEW waits AS
SELECT w.application_name AS waiter, h.application_name AS blocker
FROM pg_stat_activity w JOIN pg_stat_activity h ON h.pid=ANY(pg_blocking_pids(w.pid))
WHERE w.application_name IN ('A','B','C') AND h.application_name IN ('A','B','C');

CREATE VIEW recovery AS
SELECT gid, decision FROM pg_prepared_xacts JOIN decisions USING(gid)
WHERE database=current_database();
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh locks "$pin" harbour harbour-locks.sql
done
```

## Read the transcript

Each client has a persistent connection. An observer waits for actual blocking edges before advancing a contested step.
Compare the server errors with the client SQLSTATEs. Harbour starts with 10 units in each of jobs 1, 2 and 3.

1. Find the granted table lock and both ungranted requests in the `queue` line from `pg_locks`. A directly blocks B. C
   could share with A, but would jump ahead of B's incompatible request. A report limited to granted blockers loses the
   C → B edge. `pg_cancel_backend` cancels B's statement (57014). C sees three jobs. B still has a connection and its
   transaction rejects new work (25P02) until rollback.
2. A locks row 1, makes a savepoint and locks row 2. B's NOWAIT on row 2 fails (55P03). Rollback to the savepoint
   releases row 2 while retaining row 1. Check both NOWAIT probes. SKIP LOCKED selects job 2 ahead of job 1. That is
   useful for workers that can process jobs out of order. A report that must include every job cannot rely on it.
3. Compare the errors on row 1. `lock_timeout` limits each lock acquisition (55P03). `statement_timeout` limits the
   whole statement (57014), so the state alone cannot distinguish a deadline from operator cancellation. Check that each
   local setting returns to zero after rollback and that job 1 is available after A commits.
4. Advisory keys work only when clients follow the same convention. A's session key 11 survives rollback and needs
   explicit unlock or disconnect. Its transaction key 12 becomes available immediately after rollback. Trace B's
   try-lock replies. Each successful transaction lock in B ends with its autocommitted statement.
5. Both clients need one unit from jobs 1 and 2. They update in opposite order. Find the two edges in `waits` and match
   them to `cycle`. Each waiter requests a ShareLock on the transaction ID held exclusively by the other writer. Row
   locks themselves generally live on disk. The deadlock detector aborts one participant (40P01). The lab sets different
   detection delays to allow observation and accepts either victim. Verify 9,9,10 after the survivor commits. Retry the
   victim's entire transaction once in ascending job order and check 8,8,10. Use a consistent acquisition order across
   workers to prevent this cycle.
6. Three clients each add ten to one job and prepare under `harbour-1`, `harbour-2` and `harbour-3`. The lab enables
   four prepared slots at startup. Clients exit and the server restarts. The changes remain invisible and the locks
   survive. There is no live client to cancel. Inspect `pending` from `pg_prepared_xacts` and compare your actions to
   the coordinator's durable decisions. It committed the first and aborted the second. An old log record has no pending
   work. Each COMMIT PREPARED or ROLLBACK PREPARED runs outside a transaction block. Check 18,8,10 and only jobs 1 and 2
   available for locking. Replay should schedule nothing. Once the third decision arrives, commit it and verify 18,8,20,
   no local pending work and all three jobs available.
7. The prepared transaction list spans the cluster. A fourth transaction named `remote` has a logged commit decision but
   belongs to the `annex` database. Check that it survived local recovery and its receipt is still invisible. The runner
   connects to that database to commit it. Verify receipt 42 and zero unresolved transactions cluster-wide.

Try returning all log rows as your recovery plan. Identify the stale action. Explain why guessing rollback for an
unknown transaction could contradict an already committed participant. In practice, alert the coordinator on overdue
work, reconcile the exact global ID and database with its authoritative log, and monitor retained locks until resolved.

## Depot practice

Close the example. Implement both views from the contract. Each job starts with 40 units. The coordinator aborts the
first, commits the second and reports the third outcome later. Predict the graph at each pause and the intermediate
counts. Give both possible final states before running. Expect checks with changed decisions and empty reports.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh locks "$pin" depot depot-locks.sql
done
```

Save the release, site, commands, submitted SQL, predictions and before/after transcripts for a failed and corrected
plan. Justify every edge, identify which locks survive each rollback, distinguish both cancellation causes and explain
why the retry debited each job exactly once more. Match every recovery action to a decision and verify final units, lock
availability and replay. Record the container name and verify `docker ps -aq --filter "name=^/NAME$"` prints nothing
after substitution. Rerun to reset.
