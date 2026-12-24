# The dispatcher's third receipt

Niko needs three receipts. He can take the first three that reach his desk, or he can ask for the three highest totals.
Predict how many receipts the keeper must inspect for each request. Then follow the executor code that accounts for the
difference.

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
