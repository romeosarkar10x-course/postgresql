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

## Depot practice

Close the walkthrough. Write `depot-indexes.sql` using default classes where possible. The depot orders rows by
`id * 7919 % 30000`. Predict which page summaries will still exclude blocks. Try BRIN ranges of 4 then 16 pages. Try a
hash index on the range table and explain the rejection.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh indexes "$pin" depot depot-indexes.sql
done
```

Save the SQL, release, predictions, actual plans, row counts, rechecks, sizes, write deltas and cleanup evidence.
Explain where forcing a candidate would have obscured a sensible planner decision. Recommend a design for each lookup
and name one more workload you would measure before deploying it.
