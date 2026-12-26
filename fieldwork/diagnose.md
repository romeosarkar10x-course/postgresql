# Why did the ticket lookup slow down?

Ticket agents report slow responses after a view change. Predict which plan will change and which counters would
distinguish CPU work, storage reads and blocking. Record your predictions before reading the worked run.

Use the [cached images](operations.md#two-server-terminal-labs) from a writable, disk-backed Linux checkout with direct
I/O support, Linux process accounting and at least 64 MiB free. Submit only trusted superuser SQL. The
[driver](diagnose.sh) keeps the isolated cluster on tmpfs except for a single synthetic 48 MiB heap. The runner mounts
one writable file in a private temporary checkout directory, imposes a hard 64 MiB file size limit and removes the file
on exit. No device access or host cache flush is needed. An unsupported filesystem, missing counter or missed wait
sample fails the exercise. Check the platform and retry on a quiet machine.

## Repair the view

The table is `tickets(id int PRIMARY KEY, units int)`. The original view exposes both columns directly. The new view
projects `id+0 AS id, units`. The application runs `SELECT units FROM regressed WHERE id=7` and similar lookups. Supply
only a live view named `repaired(id, units)`. Preserve every row, including NULL values. Predict whether a copy of the
new view passes both the result and performance checks.

## Worked harbour run

```sh
cat > harbour-diagnose.sql << 'SQL'
CREATE VIEW repaired AS SELECT id,units FROM tickets;
SQL
./fieldwork/run.sh diagnose 17.12 harbour harbour-diagnose.sql
./fieldwork/run.sh diagnose 18.7 harbour harbour-diagnose.sql
```

The driver checks both directions of EXCEPT ALL against 100,000 tickets with quantities modulo 43. It checks again after
inserting new keys and changing a quantity. Read each executed JSON plan for a new key. Compare `Plan Rows` with
`Actual Rows` per loop, then multiply actual rows by loops for total output. The equality on `id+0` loses the primary
key index condition. The sequential scan discards 100,001 rows to return one. The direct projection restores an index
scan. Check shared hits and reads, and confirm zero WAL bytes for these lookups. Buffer counts already include children
and all loops.

Each replay line gives variant, calls, rows, shared hits, shared reads and total execution milliseconds from
pg_stat_statements. One session per variant warms the same 50 requests, resets counters and repeats the sequence with
the same client count, changed data, absent keys and planner settings. JIT and parallel query are off. Compare 50 calls,
40 rows, zero reads and identical ordered client output. In one 18.7 run shared hits rose from 140 to 22,150 and fell
back to 140. The repair needs at least 90% fewer hits than the regression and lower total execution time. Timings vary.
Repeat before drawing conclusions about elapsed time or larger pools.

## Match each live probe

For each isolated query, match the active PID to Linux counters and its query ID to pg_stat_statements. The driver
enables auto_explain only in the three probe sessions, with sample rate 1 and threshold zero to capture each selected
statement. Inspect the logged estimates, actual rows, loops, buffers and WAL. Per-node timing is off to limit overhead.
Sampling every statement on a busy service could add substantial logging and expose data. Compare statement read time
with the pg_stat_io delta for all client backends reading relations. That interval includes observer and catalog
traffic, so expect extra reads.

1. **CPU.** Hash 800,000 values. The active sample has no wait, user plus system ticks in Linux process statistics
   advance and Linux read bytes stay flat. A NULL wait alone leaves scheduling delays unresolved. Check the function
   scan and absence of temp spill with 64 MiB of work memory.
2. **Disk.** With the server stopped, the driver copies one frozen heap using direct writes to avoid populating the file
   cache, then links the disposable cluster to that file. Keep this technique confined to this synthetic lab. After
   restart, 6,144 TID lookups visit distinct pages in a permuted order. PostgreSQL 18 uses synchronous I/O here to keep
   accounting on the backend. Match the IO/DataFileRead wait with 6,144 shared reads, substantial read time and at least
   50,331,648 bytes charged in Linux `/proc/PID/io`. PostgreSQL reads alone can hit the OS cache. Linux counters show
   storage requests but cannot tell whether a controller or virtual disk served cached data.
3. **Lock.** A writer holds an uncommitted update. Identify its PID in the sleeping waiter's blocker array and explain
   the Lock/transactionid wait. After commit the waiter updates the same row to 2. Compare statement duration with CPU
   ticks, shared reads and the logged WAL records. The duration includes waiting for the writer.

## Independent depot run

Close the example and submit your own view with `./fieldwork/run.sh diagnose 18.7 depot depot.sql`. Repeat on 17.12.
Depot uses seed 97 for quantities, request keys and disk probe order. Explain why filtering NULL quantities can pass the
first fixture and fail the second. Rerun for a fresh cluster.

Save predictions, release, seed, SQL, command, exit status and complete plans and counters. Substitute the printed
container name for NAME in `docker ps -a --filter name=NAME` and `find . -maxdepth 1 -name '.diagnose.NAME.*'`. Expect
no matching container or directory. A reviewer should require one matched PID and statement per delay, a calculation of
the hit reduction, evidence of equal results and an explanation of why the storage experiment cannot size a production
disk. See the [checks](../tests/diagnose.sh) and the monitoring chapters for
[17](https://www.postgresql.org/docs/17/monitoring.html) and [18](https://www.postgresql.org/docs/18/monitoring.html).
