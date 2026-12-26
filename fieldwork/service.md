# Keep the dispatch service responsive

A clerk books tickets over HTTP. A worker publishes them in a batch. Predict how many queries the list endpoint sends
for three tickets and for eight. If the worker keeps one connection and HTTP handlers forget to release two, can another
clerk connect? Can an administrator still inspect the server?

Use Linux amd64 with a standalone glibc Node 26 binary (tested with 26.15.1), ldd, realpath and both cached Docker
images. Run `pnpm install --frozen-lockfile` first. The runner bundles [the service](service.cjs) with pg using esbuild
and mounts the bundle, Node and its libatomic dependency read-only. HTTP stays on private loopback, PostgreSQL on the
private Unix socket. The service, test driver, worker thread and database disappear together after the run. As with
other terminal labs, use only trusted submissions.

## Replace the loop

Supply a view named `dispatch(id,note,amount,booked)` over
`tickets(id int PRIMARY KEY, note text, amount numeric(24,6), booked timestamptz, ready boolean)`. Include each ready
ticket exactly once. Preserve NULL, every fractional digit and the instant of booking. The handler orders by id. Try it
yourself before opening the example.

<details>
<summary>One solution</summary>

```sh
cat > harbour-service.sql << 'SQL'
CREATE VIEW dispatch AS
SELECT id,note,amount,booked FROM tickets WHERE ready;
SQL
./fieldwork/run.sh service 17.12 harbour harbour-service.sql
./fieldwork/run.sh service 18.7 harbour harbour-service.sql
```

</details>

## Read the run

1. Follow the migration transaction. It records and applies two steps together. A second run skips both. In `book`, a
   single checkout spans BEGIN, a backend and transaction probe, the bound insert and COMMIT. Compare the PID and
   transaction ID from RETURNING with the probe. A pool-wide query could use a different session. Division by zero adds
   one query, replaces COMMIT with ROLLBACK and returns HTTP 409. The same key then succeeds.
2. Follow the quote and SQL punctuation through a bound note. The HTTP client sends decimal and timestamp strings.
   Compare `9007199254740993.123456` with its JavaScript Number conversion. The pg timestamp parser keeps the server's
   text so `.123456` survives. UTC display moves the +05:30 input to the previous day. Verify both INSERT RETURNING and
   a later GET. The worker changes visibility between two GETs.
3. Compare `/loop` with `/ready`. Both must produce the same ordered JSON. The first performs one ID scan and a separate
   lookup for each ticket. The second has a budget of one query, even for an empty batch. Inspect the per-request
   counter inside the handler. It counts calls to pg, including transaction control.
4. Two retained leases simulate a leak. With four server slots and one reserved for superusers, a fourth ordinary
   connection fails with 53300. A fresh administrator sees three idle clerks. One HTTP request can wait for checkout.
   The next gets 503 immediately and the waiter gets 503 after 1500 ms. Neither sends SQL. After both releases,
   `pg_sleep(5)` reaches the 500 ms statement timeout (57014, HTTP 504). Check the successful GET and pool counts after
   recovery. Distinguish these deadlines from the HTTP test client's five-second limit.

## Independent replay

Close the guide. Write `depot.sql` and run `./fieldwork/run.sh service 18.7 depot depot.sql` and again on 17.12. Record
your predicted and actual counts. Explain which failure could leave an open transaction, which consumes a backend and
why a larger HTTP pool alone could hurt the worker. Trace the release path on each failure and verify cleanup. The
[checks](../tests/service.sh) include an alternative view and four incorrect submissions.
