# The dispatcher's third receipt

Niko needs three receipts. He can take the first three that reach his desk, or he can ask for the three highest totals.
Predict how many receipts the keeper must inspect for each request. Then follow the executor code that accounts for the
difference.

## Follow a live query

The dispatch desk sees one sum. Which processes did the work? Cache
[both pinned Docker images](operations.md#two-server-terminal-labs) and work from the repository root. This terminal
investigation uses a new offline cluster each time. The source tour below is a separate exercise.

### Predict and submit

The harbour fixture loads IDs 1 through 30,000 into `receipts`. The view `unpaid` keeps the first half. A local psql
client named `dispatch` runs `SELECT sum(gate(id)) FROM unpaid`. Each call returns the same ID after acquiring a shared
transaction advisory lock. Another session holds the conflicting exclusive lock until the sample is complete. The
[driver](processes.sh) requests two workers, disables leader participation in the scan and lowers parallel costs for
this experiment. Predict the result, which PIDs will wait on the lock and which will remain after disconnect.

Submit a view called `roster` with one row per selected process. Include only the dispatch client backend, parallel
workers, checkpointer, background writer, WAL writer, autovacuum launcher and autovacuum workers. Return `pid`,
`owner_pid` (the parallel leader for workers in its group, otherwise the process itself), `role` (exact backend type),
`state`, `category` (wait type) and `event` (wait name). Preserve NULLs. The grader checks all rows, including
duplicates, against fresh activity at multiple points. Use only your own trusted SQL in the disposable superuser
session.

### Worked harbour run

```sh
cat > harbour-processes.sql << 'SQL'
CREATE VIEW roster AS
SELECT pid, coalesce(leader_pid,pid) AS owner_pid, backend_type AS role,
       state, wait_event_type AS category, wait_event AS event
FROM pg_stat_activity
WHERE backend_type IN ('parallel worker','background writer','checkpointer',
                       'walwriter','autovacuum launcher','autovacuum worker')
   OR (backend_type='client backend' AND application_name='dispatch');
SQL
./fieldwork/run.sh processes 17.12 harbour harbour-processes.sql
./fieldwork/run.sh processes 18.7 harbour harbour-processes.sql
```

1. Start with `leader`. Match its PID to the connection authorization line for `dispatch`. The listening server accepts
   a Unix socket connection and starts a backend for it. The local trust rule in this throwaway cluster allows the
   session. Only the backend owning this connection sends the sum to the client.
2. Follow that PID through the debug log. The parser recognizes SQL syntax, then analysis resolves names and types.
   `debug_print_parse` shows the analyzed query tree. Find `unpaid` there. In the rewritten tree, the view's SELECT rule
   introduces a subquery containing `receipts`. Skip any setup statements without the view alias.
3. Locate `GATHER` in the planned tree. The optimizer can pull up the subquery and apply its filter directly at a
   parallel scan. Find `id <= 15000` in the executed plan logged by auto_explain for the same SELECT. Compare Workers
   Launched with the sampled workers. Scan rows are averages per loop. Partial aggregates feed Gather and the leader
   combines them to return 112,507,500. Match the disconnection record and compare the next roster.
4. In the blocked sample, look for two active workers on `Lock/advisory` with the same owner. Their leader can wait on
   `IPC/ExecuteGather`. Match the PIDs to the container's Linux `/proc/PID/cmdline` and `status` samples. An OS state of
   S means interruptible sleep. An active SQL statement can be asleep while waiting for a lock. Try reporting every
   process as its own owner. The live comparison should fail even if all counts match.
5. Read the maintenance sample. The driver enables autovacuum and deletes every even ID. It slows the vacuum with cost
   settings so you can match `pg_stat_progress_vacuum` on `receipts` to a worker, its OS title and its completion
   record. The launcher schedules workers and survives this job. A worker may show `Timeout/VacuumDelay`.
6. Match the requested checkpoint completion log to the checkpointer PID. The checkpointer coordinates writing and
   syncing dirty data at checkpoints. The background writer writes dirty buffers to make clean buffers available. The
   WAL writer periodically writes WAL. Compare the WAL position before maintenance with the later flush position. Other
   backends can flush WAL too. An advancing cluster-wide position cannot identify the flushing PID. Record the observed
   waits, which can change between samples. Idle processes need not produce individual log lines.

### Independent depot run

Close the example. Implement the contract from scratch in `depot.sql`. Predict the outcome for 50,000 IDs and three
requested workers. Run `./fieldwork/run.sh processes 18.7 depot depot.sql` and repeat on 17.12. Keep both versions,
site, predictions, SQL, commands, output and exit statuses. Explain which relation the client named and which was
scanned, account for the result from the plan, and use PIDs to distinguish query work from maintenance. A reviewer
should require evidence before and after release, identify any mismatch and reject unsupported claims about who did I/O.

Each run removes its container on success or failure. Check `docker ps -a --filter name=NAME` using the printed
container name and save the empty listing. Rerun to reset. Keep the SQL with your evidence. The
[regression checks](../tests/processes.sh) include an alternative solution and incomplete rosters. See the query path in
[17](https://www.postgresql.org/docs/17/overview.html) and [18](https://www.postgresql.org/docs/18/overview.html).

## Collect the plans

Open a PostgreSQL 17 session. From the course directory, `docker compose exec db psql -U course_admin -d night_market`
opens a suitable one. Keep one session for the entire exercise so the temporary table stays available.

```sql
SHOW server_version;

CREATE TEMP TABLE dispatch_receipts AS
SELECT n AS receipt_id, (n * 7919) % 10007 AS total
FROM generate_series(1, 10000) AS g(n);

ANALYZE dispatch_receipts;

EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT receipt_id, total FROM dispatch_receipts LIMIT 3;

EXPLAIN (ANALYZE, BUFFERS, TIMING OFF)
SELECT receipt_id, total FROM dispatch_receipts
ORDER BY total DESC, receipt_id LIMIT 3;
```

Read `actual rows` and `loops` at every node. With this index-free fixture, expect the first Limit and its Seq Scan to
emit three rows each. SQL permits any three receipts for this query. The second Limit and Sort each emit three rows, but
their Seq Scan emits all 10,000. A bounded top-N sort can retain only the best candidates in memory while inspecting
every input row. Record the observed sort method and local buffer counts.
[Reading EXPLAIN](https://www.postgresql.org/docs/17/using-explain.html)

## Visit the executor

1. Open `ExecLimit`. Find the call to `ExecProcNode(outerPlan)` and the transition to `LIMIT_WINDOWEND`. On a forward
   scan, predict whether the fourth caller request for `LIMIT 3` will reach the outer plan.
   [PostgreSQL 17 limit node](https://github.com/postgres/postgres/blob/REL_17_STABLE/src/backend/executor/nodeLimit.c)
2. In the first plan the outer node scans the table. Follow `ExecSeqScan` to its scan callback, `SeqNext`. Find where
   the callback asks the table access method for the next visible tuple. Match each successful retrieval to the plan’s
   three emitted rows.
   [PostgreSQL 17 sequential scan](https://github.com/postgres/postgres/blob/REL_17_STABLE/src/backend/executor/nodeSeqscan.c)
3. In the ordered plan, follow `ExecSort` into the first-call input loop. Locate the outer-node calls, the end-of-input
   check and `tuplesort_performsort`. Which of these must finish before the Limit can receive its first row?
   [PostgreSQL 17 sort node](https://github.com/postgres/postgres/blob/REL_17_STABLE/src/backend/executor/nodeSort.c)

**Transfer challenge.** Create an index on `dispatch_receipts (total DESC, receipt_id)` and re-run the ordered plan.
Identify the node supplying the ordering and count the rows supplied to Limit. Explain why a dispatcher requesting every
receipt could still favor a different plan.

## Optional debugger session

For a local C-level walkthrough, get the source release matching the exact 17.x version printed above. In its extracted
directory, build an unoptimized copy with debug symbols. Run these commands as your regular user on a machine with GDB
and PostgreSQL's build prerequisites. This uses a fresh, separate data directory.
[Release sources](https://www.postgresql.org/ftp/source/) ·
[PostgreSQL 17 build instructions](https://www.postgresql.org/docs/17/install-make.html)

```sh
ledger_debug=$(mktemp -d)
./configure --prefix="$ledger_debug/install" --enable-debug CFLAGS="-O0 -g"
make -j2
make install
"$ledger_debug/install/bin/initdb" -D "$ledger_debug/data"
gdb --args "$ledger_debug/install/bin/postgres" --single -D "$ledger_debug/data" postgres
```

At the GDB prompt enter `run`. At the PostgreSQL standalone prompt, enter the CREATE TEMP TABLE statement above on **one
line**, then enter ANALYZE on its own line. Press Ctrl+C to return to GDB. Enter the following commands, then issue the
unordered SELECT on one line at the standalone prompt.

```text
break SeqNext
continue
```

At the first stop, enter `bt`. Locate the sequential scan and the Limit caller on the stack. Continue through the
remaining rows. Repeat with the ordered SELECT. At the first scan callback for that statement, locate `ExecSort` between
the scan and Limit. Disable the breakpoint with `disable 1` before continuing through the remaining 10,000 rows.

For the casebook, keep both plans, the differing stack frames and one sentence predicting the effect of changing the
limit from 3 to 30. The deciding observation is how much work the parent demands from its child before the first result
can be delivered.
