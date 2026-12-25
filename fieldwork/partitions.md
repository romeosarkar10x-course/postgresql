# Which loads move at cutover?

A clerk must archive one batch and bring a staged batch online. Some of its loads already arrived through the default
partition. Two other teams want to group lane codes by membership and distribute bins by hash.

## Predict before running

Start with the [table lab](tables.md) if you have not used `tableoid::regclass` to locate a row. Use one integer column
named `id` in public throughout. The runner supplies these tables for harbour.

| Table        | Initial role             | IDs               |
| ------------ | ------------------------ | ----------------- |
| loads        | Range root on id         | All attached rows |
| retired      | From 0 up to 10          | 1, 9              |
| active_loads | From 10 up to 20         | 12                |
| overflow     | Default for loads        | 21, 28, 35        |
| incoming     | Standalone staging table | 22                |

Draw the parent scan and each leaf before and after replacing retired with incoming for the range [20, 30). Where will
new IDs 1, 19, 20, 29, 30 and NULL land? Predict what happens if you attach first. For
`SELECT id FROM loads WHERE id=20`, predict the relations scanned and rows returned with pruning off and on.

## Harbour walkthrough

Keep both original tables and every row. Route codes 1 and 3 through the list root lanes to express, all other codes
including NULL to other_lane. Create a hash root bins with bin_0 and bin_1 for the two remainders modulo 2. Predict
whether consecutive integers must alternate buckets.

Cache the pinned images from the repository root. Submit only trusted SQL, which runs as the disposable cluster owner.
Each invocation creates a fresh cluster and removes the container even after an error.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-partitions.sql << 'SQL'
BEGIN;
ALTER TABLE loads DETACH PARTITION retired;
WITH moved AS (DELETE FROM overflow WHERE id >= 20 AND id < 30 RETURNING id)
INSERT INTO incoming SELECT id FROM moved;
ALTER TABLE loads ATTACH PARTITION incoming FOR VALUES FROM (20) TO (30);
COMMIT;
CREATE TABLE lanes (id integer) PARTITION BY LIST (id);
CREATE TABLE express PARTITION OF lanes FOR VALUES IN (1,3);
CREATE TABLE other_lane PARTITION OF lanes DEFAULT;
CREATE TABLE bins (id integer) PARTITION BY HASH (id);
CREATE TABLE bin_0 PARTITION OF bins FOR VALUES WITH (MODULUS 2, REMAINDER 0);
CREATE TABLE bin_1 PARTITION OF bins FOR VALUES WITH (MODULUS 2, REMAINDER 1);
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh partitions "$pin" harbour harbour-partitions.sql
done
```

## Read the evidence

- DETACH keeps the archive and its rows under the original table identity. A new 1 now falls through to overflow. ATTACH
  checks both the incoming range and the narrower default. Moving 21 and 28 first avoids a conflict. Try omitting the
  move, read the failing constraint, restore the move and rerun. This example takes an `ACCESS EXCLUSIVE` lock on the
  parent during ordinary DETACH. Plan for blocked access during the transaction.
- The pg_partitioned_table output gives strategy (r, l or h), key, type, default and child count. A dash means no
  default. Range bounds include the lower end and exclude the upper end. List membership selects express even for
  nonadjacent codes. Both defaults catch NULL here. Hash partitions use the remainder of PostgreSQL's hash of the key.
  Find consecutive IDs in the sample that share a bucket. Hash partitioning has no default. The runner checks every
  route with `satisfies_hash_partition`.
- The runner executes the predicted query twice under `EXPLAIN ANALYZE` with constraint exclusion disabled. Each scan
  shows its relation and actual rows emitted. With pruning off, expect `active_loads:0,incoming:1,overflow:0`. Two scans
  ran and returned nothing. With pruning on, expect only `incoming:1`. The known constant lets the planner discard the
  other ranges before execution. Timing and pruning with runtime parameters need separate experiments.

## Independent depot practice

Close the example. Write depot-partitions.sql from scratch. Retire the same range, leave a gap from 20 up to 40 and
attach incoming for [40, 55). This time overflow starts with 41, 53 and 60, and incoming holds 42. Keep all other
initial rows. Use the same names, but send 2, 4 and 7 to express and split bins three ways with bin_0 through bin_2
matching their remainders. Leave lanes and bins empty. Predict the routes for 1, 39, 40, 54, 55 and NULL, then compare
scans for id=40.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh partitions "$pin" depot depot-partitions.sql
done
```

Save your predictions, SQL and both transcripts. Explain how a zero-row scan differs from a pruned partition and why
copying retired into a new table would lose its identity. Correct any mismatch and rerun the same command to reset.
These fixture checks do not record a learner pass.
