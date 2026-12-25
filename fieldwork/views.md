# Can the dispatch board stay open?

Clerks edit a live queue. A wall display reads a stored copy while dispatch refreshes it. The runner supplies
`jobs(id integer PRIMARY KEY, ready boolean NOT NULL, units integer NOT NULL)`. For minimum M the initial rows are
`(1,true,M)`, `(2,true,M-1)` and `(3,false,M+1)`.

## Predict before running

Write the visible IDs for each view. Predict what happens when a clerk reduces job 1 below the minimum or marks it
unready. Which changes reach jobs? Predict the board contents before any refresh, after the first refresh and after
clerks edit the queue. Draw arrows from each dependent object to its source. Which objects survive dropping queue? What
about dropping pending?

## Harbour walkthrough

M is 5. Build two automatically updatable views in public with the same columns and order as jobs. The inner view
pending selects ready jobs without a check option. The outer queue keeps jobs meeting the minimum. A write through queue
must satisfy both filters. Create board from queue with only id and units, initially unpopulated. Give it a unique index
covering every row so the next refresh can run with readers present.

From the repository root, cache both images. Use only trusted psql files because they run as the disposable cluster
owner. The runner calls the same file twice in separate sessions. Keep definitions in the setup branch and the refresh
command in the other branch.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-views.sql << 'SQL'
\if :setup
CREATE VIEW pending AS SELECT * FROM jobs WHERE ready;
CREATE VIEW queue AS SELECT * FROM pending WHERE units >= 5 WITH CASCADED CHECK OPTION;
CREATE MATERIALIZED VIEW board AS SELECT id, units FROM queue WITH NO DATA;
CREATE UNIQUE INDEX board_job ON board (id);
\else
REFRESH MATERIALIZED VIEW CONCURRENTLY board;
\endif
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh views "$pin" harbour harbour-views.sql
done
```

## Read the evidence

- A simple projection over a single updatable source lets PostgreSQL rewrite inserts, updates and deletes against jobs.
  The inner filter shows jobs 1 and 2. The outer filter hides job 2. Without a check option, a write can make a row
  disappear from the view. CASCADED checks both predicates on the new row, even though pending has no check option of
  its own. Expect SQLSTATE `44000` for a small update, a small insert and marking job 1 unready.
- `m|f` in pg_class means an unpopulated materialized view. Scanning it fails with `55000`, and even a qualifying index
  cannot enable the first concurrent refresh (`0A000`). The runner does a plain refresh, storing `1|5`.
- The clerk adds two units to job 1, inserts jobs 4 and 5 with M and M+1 units and deletes job 5. Check the base rows,
  including untouched jobs 2 and 3. The live queue now shows `1|7` and `4|5`. The board still shows `1|5`.
- A Repeatable Read transaction scans the board and stays open. Its read lock conflicts with the ordinary refresh, which
  hits the runner's lock timeout (`55P03`). The second branch refreshes concurrently. It needs a unique index on plain
  columns covering all rows. A partial index fails even if today's rows all match its predicate. A new reader sees both
  current rows. The first reader still sees `1|5` in its original snapshot.
- DROP VIEW queue RESTRICT fails with `2BP01` because board depends on queue. CASCADE removes both, leaving three ready
  jobs in pending. After rollback, dropping pending with CASCADE removes all three views but leaves four jobs. The
  runner rolls that back too and reads the restored board.

## Depot practice

Close the example. Write `depot-views.sql` with the same objects and two psql branches. Set M to 12. Keep both filters
for reads. On writes through queue, enforce only its own minimum. Clerks must be able to mark a job unready, taking it
out of both views. The runner tests that edit inside a transaction and rolls it back. Keep the reader online during
refresh. Predict the exact row sets, failure codes and remaining dependencies before submitting.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh views "$pin" depot depot-views.sql
done
```

Save predictions, SQL and output for both releases. Diagnose one intentional failure, such as a refresh that times out.
Explain why the display can be stale even after a successful refresh. Fix the file and repeat the same command for a
fresh cluster. The container is removed on success or failure. These scripted checks record no independent pass.
