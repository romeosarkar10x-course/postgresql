# Choose an index for the dispatch desk

Which index would you keep for a clerk looking up a single crate? How would your answer change for all crates in a
rectangle, a sequence of IDs or a handling category? Predict which scans the planner will choose and which index will
suffer most when crates arrive out of order.

## Harbour walkthrough

Each table holds the same 30,000 crates in ascending ID order. The integer `id` runs from 1 to 30000. Point `location`
is (id modulo 200, id divided by 200 with integer division). Integer array `flags` holds id modulo 1000 and a universal
flag 1000. Leave `bare` unchanged. Give each sample exactly one ordinary single-column index with the stated method and
operator class. Names are up to you.

| Table         | Operator class  | Lookup                              |
| ------------- | --------------- | ----------------------------------- |
| sample_btree  | int4_ops        | `id BETWEEN 12000 AND 12019`        |
| sample_hash   | int4_ops        | `id = 12017`                        |
| sample_gist   | point_ops       | `location <@ box '(10,60),(14,63)'` |
| sample_spgist | quad_point_ops  | same rectangle                      |
| sample_gin    | array_ops       | `flags @> ARRAY[17]`                |
| sample_brin   | int4_minmax_ops | same range as B-tree                |

A second set of copies has four columns. Integer `lane` is id modulo 100, `id` is the crate number, text `label` is
`Crate` followed by the number, and Boolean `ready` means id modulo 5 equals 2. Leave `unindexed` alone. Give each of
these tables one B-tree and predict the path before running the script.

- On `by_lane`, supply `ORDER BY lane, id DESC LIMIT 20` directly. On `by_id`, swap the two keys for comparison.
- On `folded`, support `lower(label) = 'crate17'`. Will the same index help `label = 'Crate17'`?
- On `queue`, enforce one ready crate per (lane, id). Return its label from the index. Allow another row for the same
  key while inactive. Predict whether changing only the label would allow a second ready row.

Cache both images once. Run trusted SQL only. Each run starts a disposable offline cluster.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-indexes.sql << 'SQL'
CREATE INDEX ON sample_btree USING btree (id int4_ops);
CREATE INDEX ON sample_hash USING hash (id int4_ops);
CREATE INDEX ON sample_gist USING gist (location point_ops);
CREATE INDEX ON sample_spgist USING spgist (location quad_point_ops);
CREATE INDEX ON sample_gin USING gin (flags array_ops);
CREATE INDEX ON sample_brin USING brin (id int4_minmax_ops) WITH (pages_per_range=4);
CREATE INDEX ON by_lane (lane, id DESC);
CREATE INDEX ON by_id (id DESC, lane);
CREATE INDEX ON folded (lower(label));
CREATE UNIQUE INDEX ON queue (lane, id) INCLUDE (label) WHERE ready;
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh indexes "$pin" harbour harbour-indexes.sql
done
```

## Read the evidence

An operator class connects a type to operators and support functions for one access method. The two `int4_ops` classes
share a name. The B-tree can follow sorted keys to both range bounds. Hash probes one bucket for equality and checks
matches against the heap. Replacing the B-tree with hash cannot answer the range through an index condition.

GiST searches bounding regions. SP-GiST partitions the plane into quadrants here. Both support the point-in-box operator
and should return the same 20 IDs, including the edges. GIN indexes individual array elements and combines their row
references for containment. Expect 30 hits for flag 17. An index returning all crates for flag 1000 would leave almost
all of the heap work to do.

The [runner](indexes.sh) prints the planner's actual choice after ANALYZE. It then discourages sequential scans to show
the available index path, checks its condition and compares sorted IDs including duplicates with a sequential scan.
Expect 20 IDs for each range and one for equality. A bitmap index scan supplies candidates to a heap scan. BRIN stores
minimum and maximum IDs for groups of pages. Even in order, a group can overlap the requested range without every crate
qualifying. Read lossy blocks alongside rows removed by recheck.

Compare index main-fork bytes before inserts. EXPLAIN ANALYZE actually inserts the same 500 new crates into each copy.
Subtract the unindexed insert's WAL bytes from each total. These counts measure logging for this batch. Page splits,
summary changes and GIN's pending list can shift work to a later batch. Avoid drawing throughput conclusions from one
delta.

## Read the design plans

The second set of probes discourages sequential and bitmap scans to expose available paths. A sequential scan can still
win when no usable index exists. The runner compares the actual ordered IDs or projected values to the same query on
`unindexed`. Each point lookup has one result in this fixture.

- A forward scan of `by_lane` reads each lane together, newest ID first. The swapped keys interleave lanes, so `by_id`
  needs a Sort before Limit. Reading backward reverses both directions together.
- The expression index stores the result of immutable `lower(text)` for each row. Look for `lower(label)` in the index
  condition. Raw equality uses a sequential scan here even though this particular label matches.
- The predicate `ready AND lane=17 AND id=17` implies the partial index predicate. Dropping `ready` requires a path that
  also finds inactive rows. The planner cannot rely on today's accidental correlation between lane and readiness.
  INCLUDE stores the label as payload. A second ready (17,17) with a different label still violates uniqueness. The
  runner repeats this check for (2,30002) after the batch arrives. The runner also inserts an inactive duplicate and a
  ready (18,17) successfully.

Track **Heap Fetches** for `SELECT label FROM queue WHERE ready AND lane=17 AND id=17`. After VACUUM the all-visible bit
lets PostgreSQL trust the index entry without visiting the heap. Updating the label clears visibility information. The
plan still says Index Only Scan, but the executor checks heap versions. Expect a positive count even for one result. The
final vacuum forces index cleanup and scans every page to remove dead entries and restore zero fetches. Autovacuum is
disabled on the design copies for this experiment.

Compare the four size and WAL lines against `unindexed` for this row shape. Only 100 of the 500 arrivals are ready. How
does that affect the cost of carrying a label? The batch measures inserts separately from the earlier label update.

## Depot practice

Close the walkthrough. Write `depot-indexes.sql` using default classes where possible. The depot orders rows by
`id * 7919 % 30000`. Predict which page summaries will still exclude blocks. Try BRIN ranges of 4 then 16 pages. Try a
hash index on the range table and explain the rejection.

Supply the lane order with a backward scan. Predict what will happen if you reverse only one direction, use
`upper(label)`, remove INCLUDE, or change the predicate to `NOT ready`. Run each mistake separately, record the first
failed check, then restore a passing design. Explain which version could silently permit duplicate ready keys.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh indexes "$pin" depot depot-indexes.sql
done
```

Save the SQL, release, predictions, actual plans, row counts, rechecks, sizes, write deltas and cleanup evidence.
Explain where forcing a candidate would have obscured a sensible planner decision. Recommend a design for each lookup
and name one more workload you would measure before deploying it.
