# Where does adding clients stop helping?

The harbour is considering a larger pool for its order service. Predict when adding clients will hurt p99 and whether
the same pool size makes sense for lookups and counter updates. Use the
[cached images](operations.md#two-server-terminal-labs) from the repository root. Submit only trusted superuser SQL. The
[driver](load.sh) uses a disposable, network-isolated cluster on tmpfs. Client and server share two CPUs and 1792 MiB.
The lab allows 256 processes, 210 server connections and 180 seconds by default.

## Predict and submit

Two million orders have consecutive keys. Eight of every ten belong to merchant 1. The rest are split across 100 other
merchants. A uniformly sampled order therefore sends 80% of requests to one merchant on average. Each merchant has 16
counter rows, selected by the order's thousand-key group modulo 16. Predict how this changes contention compared with a
single counter.

Read the three scripts in the driver. A read looks up a merchant. A write increments the corresponding counter in one
UPDATE with a subquery. A mixed transaction reads the merchant with `\gset` and updates the counter inside BEGIN and
COMMIT. Both write paths must add exactly one per successful transaction.

Submit two live views. The driver checks them first against small fixtures with failures and retries, then against all
measured runs. Duplicates matter.

- `latency(run_id,successes,errors,retries,p50,p95,p99)` reads `samples(run_id int,us bigint,retries int)`. One row
  represents a completed script. A NULL latency marks a failed transaction. Sum retries across all rows. For each
  percentile, select successful latency number `ceil(fraction * successes)` in ascending order, starting at 1. Return
  microseconds. For example, two retries followed by a final failure count as one error and two retries.
- `saturation(workload,cache,clients)` reads `runs(id int,workload text,cache text,clients int,trial int,tps numeric)`.
  For each workload and cache condition, average TPS across repeats at each client count. Report the smallest tested
  count reaching at least 90% of that group's highest mean. This operational definition allows a noisy plateau. With
  means of 90, 100 and 95 at 5, 10 and 25 clients, report 5.

## Worked harbour run

```sh
cat > harbour-load.sql << 'SQL'
CREATE VIEW latency AS
SELECT run_id,count(us) AS successes,count(*) FILTER (WHERE us IS NULL) AS errors,sum(retries) AS retries,
       percentile_disc(.50) WITHIN GROUP (ORDER BY us) AS p50,
       percentile_disc(.95) WITHIN GROUP (ORDER BY us) AS p95,
       percentile_disc(.99) WITHIN GROUP (ORDER BY us) AS p99
FROM samples GROUP BY run_id;
CREATE VIEW saturation AS
WITH rates AS (
    SELECT workload,cache,clients,avg(tps) AS rate FROM runs GROUP BY workload,cache,clients
), peaks AS (
    SELECT *,max(rate) OVER (PARTITION BY workload,cache) AS peak FROM rates
)
SELECT workload,cache,min(clients) AS clients FROM peaks WHERE rate>=.9*peak GROUP BY workload,cache;
SQL
./fieldwork/run.sh load 17.12 harbour harbour-load.sql
./fieldwork/run.sh load 18.7 harbour harbour-load.sql
```

1. Verify the distribution line shows 2,000,000 orders, 1,600,000 hot orders and 101 merchants. Each script runs with 5,
   10, 25, 50, 100 and 200 clients. Two trials per level use harbour seeds 421 and 422. Each pgbench invocation uses two
   worker threads, persistent connections, prepared mode and at most three tries. Repeating a seed reproduces the random
   inputs under the same configuration. Scheduling and timings can still vary.
2. Each cold measurement starts after a server restart clears shared buffers. It includes the cost of populating them as
   the script runs. Warm follows the cold run and eight additional unmeasured transactions per client with the seed
   increased by ten. The measured warm run reuses the cold seed and starts new sessions. Shared buffers carry over
   between these sessions. The driver never flushes the OS cache, and tmpfs cannot measure physical disk reads. Counter
   values and row versions accumulate across runs. The driver reconciles the total after each measurement, including
   warmup writes.
3. Check 32 transactions per client in each measured row. With these flags, pgbench logs client and sequence in columns
   one and two, elapsed microseconds or a failure marker in three and retry count in seven. The driver checks complete
   client sequences across both logs and reconciles errors and retries with pgbench's summary. A fatal client error
   aborts the lab. TPS comes from that summary and excludes initial connection time. Compare like workloads because
   mixed transactions do more work per completion.
4. Inspect all 72 rows and six saturation points. In one 18.7 depot cold read sweep, 5 clients averaged 109,210 TPS and
   10 peaked at 158,065. At 50 the mean was still 143,255, above the 142,258 threshold, but 10 was the first qualifying
   count. Trial one's p99 grew from 615 µs at 10 clients to 2,605 µs at 50. Check both repeats before recommending a
   pool size. A peak at the last point can leave saturation beyond the tested range unresolved. These short runs teach
   measurement. Repeat longer on representative hardware before sizing a real pool.

## Independent depot run

Close the solution and write both views for depot. Merchant 1 has 60% of the orders. The base seed changes to 911. Run
`./fieldwork/run.sh load 18.7 depot depot.sql` and repeat on 17.12. Save predictions, SQL, versions, commands, exit
statuses, full tables and cleanup evidence from `docker ps -a --filter name=NAME` using the printed container name.
Expect an empty listing after success or failure. Rerun for a fresh cluster.

A reviewer should require a recomputation of one saturation point, a comparison of p99 at two pool sizes and an
explanation of what was warmed. Try counting retried transactions instead of retries and explain the rejection. Use the
[checks](../tests/load.sh) and pgbench references for [17](https://www.postgresql.org/docs/17/pgbench.html) and
[18](https://www.postgresql.org/docs/18/pgbench.html).
