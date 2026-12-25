# Which rows survive the night shift?

One clerk wants a private work list. Two others share a rebuildable cache. Receipts must survive a crash, and the
dispatch office maintains its own manifest. Compare two ways to group related rows as well.

## Predict before running

Draw columns for the owner after commit, another session while the owner is connected, a new session after disconnect, a
clean restart and crash recovery. Mark whether each relation exists, which rows you expect and where each row lives. For
the two parent tables predict the results of scanning the parent with and without ONLY. What happens to an insert aimed
at each parent? If dispatch changes a row, will a new query see it?

Use a fresh SQL file with empty tables, each with just `id integer`. Use public for all shared objects. The runner
provides a postgres_fdw server named `upstream` and a user mapping to another database in the same disposable cluster.
Dispatch owns `public.boats` and `public.trains` there. Each has an integer id. All connections use private Unix
sockets.

## Harbour walkthrough

Keep receipts durable. Keep scratch rows across commits in one session. Let everyone use cache, accepting loss on a
crash. Store general notes in a parent and return notes in its child. Route ID 11 to local_route through routes. Map
manifest to boats for reads and writes.

From the repository root, cache the two pinned images. Submit only trusted SQL because the runner executes it as the
disposable cluster owner. Each run starts empty and removes the container even on failure.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-tables.sql << 'SQL'
CREATE TABLE receipts (id integer);
CREATE TEMP TABLE scratch (id integer) ON COMMIT PRESERVE ROWS;
CREATE UNLOGGED TABLE cache (id integer);
CREATE TABLE notes (id integer);
CREATE TABLE returns () INHERITS (notes);
CREATE TABLE routes (id integer) PARTITION BY LIST (id);
CREATE TABLE local_route PARTITION OF routes FOR VALUES IN (11);
CREATE FOREIGN TABLE manifest (id integer) SERVER upstream
    OPTIONS (schema_name 'public', table_name 'boats');
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh tables "$pin" harbour harbour-tables.sql
done
```

## Read the evidence

- `before commit|11` confirms the insertion. `owner|r|t|11` shows a temporary ordinary relation containing 11 after
  commit. In `observer|t|1|11|11`, the name cannot resolve for the second clerk even though one temporary catalog entry
  exists. Both shared rows are visible. After disconnect the catalog count falls to zero.
- Read the public catalog output as name, relation kind, persistence, partition flag, column and type. Ordinary
  relations use kind `r`. Persistence distinguishes permanent `p`, unlogged `u` and temporary `t`. A partitioned root
  has kind `p` and a foreign table has kind `f`. A permanent definition alone tells you little about row storage.
- Both hierarchies have links in pg_inherits. The runner inserts 11 into notes and 12 directly into returns. The
  `tableoid::regclass` values identify the storing tables. Scanning notes includes both rows, while ONLY notes finds 11.
  Inserting 11 into routes sends it to local_route. ONLY routes finds zero rows because the root has no heap.
- The runner reads 11 through manifest, changes it to 13 at dispatch, then writes 14 through manifest. Dispatch must now
  see 13 and 14. A local snapshot would go stale. Availability and durability of foreign rows depend on the source.
- Read the restart lines as receipts, cache, notes including descendants, routes and manifest. Fast shutdown is clean,
  so both receipts and cache retain 11. Immediate shutdown forces recovery. Expect `11|empty|{11,12}|11|{13,14}`.
  Changes to unlogged data bypass write-ahead logging. Recovery truncates the cache, leaving its definition available
  for a rebuild. The source here uses logged tables and restarts with this cluster.

## Depot practice

Close the example and write `depot-tables.sql` from the requirements. Keep the same names and types. This time discard
scratch rows on every commit while keeping the table until disconnect. Route 42 to local_route and read and write trains
through manifest. All other policies stay the same. The runner uses 42 in place of 11 throughout. Predict the new
observer, owner and restart output before running.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh tables "$pin" depot depot-tables.sql
done
```

Save both predictions, SQL and output. Explain why a shared cache cannot replace scratch and why a plain inheritance
child would break automatic routing. Diagnose one deliberate error, such as mapping the wrong source. Fix it and rerun
the same command to reset. A successful run checks these fixtures only. It does not record an independent pass.
