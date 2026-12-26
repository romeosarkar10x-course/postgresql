# Recover a pinned parcel table

The parcel queue keeps old versions after a worker finishes vacuuming. Before rebuilding anything, predict whether the
worker saw enough churn, whether an older reader needs those versions and which operations would block a new reader.

Cache both [pinned images](../manual/postgres-image.sh). The [driver](maintenance.sh) uses an isolated disposable
cluster on temporary storage. Submit trusted SQL only. The runner removes the cluster on exit.

## Set a policy

On `parcels`, set the per-table dead tuple threshold to the supplied psql variable `:threshold` and the vacuum scale
factor to zero. This makes the threshold independent of the table size. The driver isolates this trigger by disabling
insert-triggered vacuum and raising the analysis threshold on that table. At the harbour, compare 81 deletes against
both the new threshold of 80 and a policy of 50 plus 20% of 60,000 rows. Eligibility requires exceeding the threshold. A
worker can arrive later.

Write `warning(x int, m int)` returning text for nonnegative XID and MultiXact ages. Our local policy warns at 90% of
200 million transactions or 400 million MultiXacts respectively. Return `xid`, `mxid`, `both` or `ok`. Include equality.
These synthetic alerts give an operator time to investigate wraparound risk. They simulate neither server log messages
nor shutdown limits. No server counters are advanced artificially. Try the exercise before reading the example.

```sh
cat > harbour-maintenance.sql << 'SQL'
ALTER TABLE parcels SET (autovacuum_vacuum_threshold = :threshold, autovacuum_vacuum_scale_factor = 0);
CREATE FUNCTION warning(x int, m int) RETURNS text LANGUAGE sql AS $$
    SELECT CASE WHEN x >= 180000000 AND m >= 360000000 THEN 'both'
                WHEN x >= 180000000 THEN 'xid'
                WHEN m >= 360000000 THEN 'mxid'
                ELSE 'ok' END
$$;
SQL
./fieldwork/run.sh maintenance 17.12 harbour harbour-maintenance.sql
./fieldwork/run.sh maintenance 18.7 harbour harbour-maintenance.sql
```

## Follow the oldest reader

1. Two compatible share locks on one row create a MultiXact. Compare `mxid_age(relminmxid)` with `age(relfrozenxid)`
   across the run. These measure different counters. Explain why one can fall while cleanup is still pinned. For each
   synthetic alert, calculate the remaining margin to each policy budget. Investigate old relations, long transactions
   and worker progress before either margin runs out.
2. The session named `writer` now holds a repeatable read snapshot. Find the oldest other backend by
   `age(backend_xmin)`, then check its PID, state and horizon against the reader. After the deletes, find the worker
   count and estimated dead tuples. A completed vacuum can leave every deleted version visible to that reader.
3. The driver pauses automatic cleanup for this table, repeats the old count, ends the reader and verifies release.
   Follow `pg_stat_progress_vacuum` through a sample of the cost-delayed freeze. Compare pages scanned with pages marked
   all-frozen in the visibility map after completion. Forcing index cleanup removes dead references even for this small
   delete. Check the remaining live rows and both ages. In production, coordinate with the transaction owner and check
   replication slots and prepared transactions too. Leave automatic maintenance enabled.

## Choose a maintenance window

Each operation starts with a fresh indexed table four times the queue size, with three of every four rows deleted.
Compare the main heap and index file sizes in bytes and reusable heap space from `pgstattuple`. Subtract after from
before for each file. These figures exclude auxiliary forks, temporary copies and WAL. Budget extra working space for a
rewrite.

| Operation                  | Check                                                        |
| -------------------------- | ------------------------------------------------------------ |
| VACUUM with truncation off | More reusable space within the same heap file                |
| ANALYZE                    | Column statistics and unchanged file sizes                   |
| CLUSTER                    | A smaller heap rewritten in index order and a smaller index  |
| VACUUM FULL                | A compact heap and rebuilt index without an ordering request |
| REINDEX INDEX CONCURRENTLY | A smaller valid index and unchanged heap file size           |

An observer polls granted table locks about every millisecond. The first-to-last sample span estimates the observed
portion of the hold. It can miss the edges or gaps between samples. Elapsed time brackets the whole command including
client overhead and waits, an upper bound on the hold. Neither measure covers every index lock. Compare
`AccessExclusiveLock`, which blocks ordinary reads, with `ShareUpdateExclusiveLock`, which allows ordinary reads and
writes but conflicts with another such maintenance operation. Concurrent reindex can still wait for old transactions.
Avoid extrapolating these temporary-storage timings to production.

Close the guide and submit a fresh file with `./fieldwork/run.sh maintenance 18.7 depot depot.sql`. Repeat on 17.12. Use
80,000 parcels and a threshold of 160 to predict the live and retained counts. Save both runs, the oldest reader, age
and freeze evidence, alerts and space and timing comparisons. Justify a choice for a busy queue that needs index space
back. Compare the [alternative and rejected policies](../tests/maintenance.sh).
