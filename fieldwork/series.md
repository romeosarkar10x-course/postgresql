# Can the meter report survive a missed refresh?

A meter reports watts at irregular intervals. Predict what happens when the server stops for two ticks and the next
refresh takes longer than its interval. Keep the two scheduler reports, the lock observations and the restored hit list.
Explain which hours need correction before retiring yesterday's partition.

## Prepare the optional lab

Cache both [pinned images](../manual/postgres-image.sh). Download the Debian trixie amd64 builds of pg_cron 1.6.8 from
the [package list](series.sha256) at the repository root. Set `SERIES_PACKAGES` to use a different cache.

```sh
(
    set -eu
    mkdir -p .series
    while read -r hash url; do
        file=.series/${url##*/}
        curl -fsSL "$url" -o "$file"
        echo "$hash  $file" | sha256sum -c -
    done < fieldwork/series.sha256
)
./fieldwork/run.sh series 17.12
./fieldwork/run.sh series 18.7
```

The [runner](series.sh) verifies the selected package and unpacks it beside a temporary server copy. It preloads
pg_cron, selects the UTF8 meters database and runs jobs with background workers. The external scheduler is a small shell
loop using separate psql sessions. It shares the offline container and survives a database stop only. Docker removes the
cluster and archive on exit. Use `sh tests/series.sh` to check both releases and reject damaged packages.

## Read the hourly report

Each cell shows sample count and sum of readings for a UTC hour starting on January 1 or 2, 2026. A sum of sampled watts
cannot tell you energy consumed without a sampling model.

| Stage        | 21:00 | 22:00 | 23:00 | 00:00 |
| ------------ | ----- | ----- | ----- | ----- |
| First report | 1/10  | 0/–   | 1/20  | 0/–   |
| After replay | 2/17  | 0/–   | 1/20  | 1/0   |

Trace the left join from `generate_series` to the readings. Why count observed timestamps instead of all joined rows? An
empty hour has a NULL sum. A real zero arrives at midnight in the newly created day2 partition. The delayed 21:45
reading then lands in day1. Each refresh replaces all four buckets by key. Adding the recalculated totals to prior
totals would double count on retry.

## Compare the schedulers

1. Both start with the same report. The one-second pg_cron job stops with the server. Look for a gap in successful runs
   across restart. The shell instead sees two failed connections. Neither history identifies which readings arrived
   late. Recompute the open event-time window even if a timer does not replay missed ticks.
2. A writer holds an exclusive table lock after restart. Find two blocked reads, one per scheduler. After another two
   seconds, only one instance of the same cron job is running. Compare its end with the next start in
   `cron.job_run_details`. The shell issues a competing call that returns busy because the first holds a transaction
   advisory lock. Release the writer and retry. Separate keys and reports let both policies run in one database.
3. Check both refreshed reports before retirement. For a shared destination, use one common lock key for all writers.
   Explain when you would prefer an external failure alert over a scheduler that shares the database's availability.

## Retire and recover a day

Stop both refreshers and drain active jobs. Detach day1, capture a custom-format dump, then drop the detached table. The
current partition still has the zero reading, and a write for the expired day must fail. Confirm that both hourly
reports survive. In a rolling deployment, close the old buckets and advance the refresh window before resuming jobs.
Rerunning this fixed query after detachment would overwrite archived totals with gaps. Route later corrections through
an explicit archive repair.

Restore day1 as a separate table. Compare every ordered timestamp, reading, UTF8 note byte sequence, JSONB value and
simple text-search match with the pre-dump snapshot. The alert search with site 北 must return 10 and 7 in observation
order. Why would checking the row count alone miss a swapped note or a changed JSON type? For a retest, move the late
reading to 22:45 and predict the new buckets and search order before changing the assertions.
