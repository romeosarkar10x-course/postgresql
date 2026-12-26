# Can the stock service afford a faster replay?

Every stock item needs five revisions. A smaller write count can make the replay look faster. More sort memory can
remove temporary files while leaving too little room for concurrent clients. Decide which changes to admit before you
see the [driver](budget.sh) results. Use the [cached images](operations.md#two-server-terminal-labs) from the repository
root. Only submit trusted SQL. It runs as postgres inside an offline disposable cluster.

## Set the policy

Submit a persistent view `verdict(label,projected_kb,max_ms,max_temp,accept)` over `runs`. Return each candidate once
and exclude the three baselines named base1, base2 and base3. Use the following input columns.

- `label` is a text key. Compute independent ceilings for elapsed `ms` (numeric) and `temp_bytes` (bigint). Take 125% of
  each worst baseline, without rounding. Three repeats and 25% headroom are a local exercise policy. On a busy system,
  repeat across representative load windows and justify the margin against observed variability.
- All memory inputs are integer KiB except the numeric hash `multiplier`. Count `shared_kb` once for shared_buffers and
  allow two independent maintenance jobs at `maintenance_kb` each. For every simultaneous client, allow the leader plus
  `workers` parallel workers. Each may have one sort at `work_kb` and one hash at `work_kb × multiplier` live together.
  Assume private hash tables. Sum these allowances as `projected_kb`.
- Accept only if `correct` is true, integer `clients` fits the ordinary connection `slots`, projected memory fits 65,536
  KiB and neither measured ceiling is exceeded. Equality passes. Reserve three of twelve slots for superusers. Parallel
  workers use a separate worker pool.

Harbour forecasts four clients. With 32 MiB shared buffers, two 8 MiB maintenance jobs, two workers per leader, 64 KiB
work_mem and hash_mem_multiplier 2, predict 32,768 + 16,384 + 4 × 3 × 192 = 51,456 KiB. Recalculate for 8 MiB work_mem
and for ten clients at the original settings. Which constraint fails in each case?

## Worked harbour run

```sh
cat > harbour-budget.sql << 'SQL'
CREATE VIEW verdict AS
WITH baseline AS (
    SELECT max(ms)*1.25 AS max_ms, max(temp_bytes)*1.25 AS max_temp
    FROM runs WHERE label LIKE 'base%'
), projected AS (
    SELECT *, shared_kb + maintenance_kb*2
              + (work_kb + work_kb*multiplier)*(1+workers)*clients AS projected_kb
    FROM runs WHERE label NOT LIKE 'base%'
)
SELECT label, projected_kb, max_ms, max_temp,
       correct AND clients <= slots AND projected_kb <= 65536
       AND ms <= max_ms AND temp_bytes <= max_temp AS accept
FROM projected CROSS JOIN baseline;
SQL
./fieldwork/run.sh budget 17.12 harbour harbour-budget.sql
./fieldwork/run.sh budget 18.7 harbour harbour-budget.sql
```

## Read the evidence

First check the supplied boundary cases. A 125 ms run at exactly 250 temporary bytes and 65,536 KiB passes. Even at
20–40 ms, the lost, ram and pool cases must fail. Then use the fresh live results.

1. Each trial starts with 8,000 items at revision zero. Each round sorts the padded items, updates every revision and
   commits. Compare three five-round baselines to replay. Check elapsed milliseconds and deltas of pg_stat_database
   temp_bytes and temp_files after flushing statistics. The one-round lost trial fails the exact key and revision check.
   Compare the 8 MiB ram trial's files to the baseline. Record the decision even if timing varies enough to reject
   replay.
2. Read peak lines as Linux VmHWM in KiB for the writing backend and maximum client connections sampled at round
   boundaries. Shared mappings count toward resident size. Adding backend peaks can double count them. The timed probe
   uses one writer, while the policy forecasts simultaneous demand. The pool case models ten clients without opening ten
   sessions. The projection omits other process overhead and OS cache. Keep headroom outside this allowance and measure
   total memory separately before deployment.
3. Follow the last trial through two more commits during a cost-delayed manual vacuum. Match its PID, phase and scanned
   blocks to the total. Compare pgstattuple dead bytes and free space at churn, overlap and clean. Scans can prune dead
   versions before vacuum. Reusable space can remain allocated. Compare pgstatindex leaf density and deleted pages with
   index bytes before and after REINDEX. A dense set of live leaves can coexist with many deleted pages. Calculate the
   bytes saved by rebuilding and explain the locking cost. The final check requires revision seven for every item.

For a fresh attempt use depot on both pins with 10,000 items and six forecast clients. Write the view independently,
record both thresholds and explain every rejection. Save commands, predictions, observed peaks, space changes and
cleanup evidence. The [checks](../tests/budget.sh) also exercise an alternative view and ten incorrect submissions per
release.
