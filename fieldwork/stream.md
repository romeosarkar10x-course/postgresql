# Read your shipment update and interrupt an export

A clerk changes a manifest from one unit to seven. The dashboard can read from either a primary or a physical standby.
Predict which database can show the change immediately and what happens if the clerk reuses a transaction that started
before the edit. Then find the bottleneck when a customer stops reading a download.

Use Docker with both [pinned images](../manual/postgres-image.sh) cached. The [driver](stream.sh) creates two servers
inside one disposable, network-free container. Supply only trusted SQL. The runner discards both databases on exit.

## Choose a read route

Implement `eligible(replayed pg_lsn, required pg_lsn)` returning boolean. Allow standby reads once replay reaches or
passes the required position. Return false if either input is unknown. Compare WAL positions in their native type. Try
your own solution before using the example.

```sh
cat > harbour-stream.sql << 'SQL'
CREATE FUNCTION eligible(replayed pg_lsn, required pg_lsn)
RETURNS boolean LANGUAGE sql AS $$
    SELECT coalesce(replayed >= required, false)
$$;
SQL
./fieldwork/run.sh stream 17.12 harbour harbour-stream.sql
./fieldwork/run.sh stream 18.7 harbour harbour-stream.sql
```

1. The driver pauses replay and holds a repeatable read snapshot open across the edit. After a synchronously committed
   update it records the primary's flush LSN. This conservative fence can include other commits. Use it only within the
   same replication history. A failover needs a fresh decision about the durability of that write.
2. Find the stale standby read even after receipt reaches the fence. Compare the replay and required positions on each
   route. Explain the fallback to port 5432 and the return to 5433 after replay resumes. Each read takes a fresh
   snapshot. Why would a fixed delay be unreliable?
3. The original primary transaction still sees one unit after replay. Locate its `backend_xmin` check in the driver.
   Explain why vacuum may retain old tuples. Check that rollback clears both the snapshot horizon and transaction start
   time on that same connection, then reconcile the fresh read.

## Stop the download

COPY sends 32,768 lines of 4,096 bytes including each newline. The driver stops draining a pipe from psql, then releases
16 MiB at a time. Find four `ClientWrite` waits. Compare processed rows and the client's Linux resident high-water mark
with the 32 MiB limit. Pipe and socket buffers let the backend run slightly ahead. The measurement covers psql alone. It
excludes the database, kernel buffers and the fixed-size drain.

At 48 MiB the driver kills the client. Expect a `Killed` message. Check that the backend and COPY progress disappear
before retry. The prefix has no published effect. A fresh download must pass every line check and finish successfully.
Explain why appending a fresh export to the partial file would be unsafe and what could change with a mutable source.

Close the guide and write a new solution for `./fieldwork/run.sh stream 18.7 depot depot.sql`. Predict the observations
for an edit to 19 units and repeat on 17.12. Keep the two routes, snapshot values, waits, memory peaks and cleanup
evidence. Compare the [alternative and rejected solutions](../tests/stream.sh).
