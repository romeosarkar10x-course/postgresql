# Did the booking commit?

A clerk reserves three units from 100 at the harbour. The socket closes while the clerk waits for COMMIT. Predict what a
fresh connection might see. What could happen if the clerk generates a new request ID and tries again?

Follow the [Node service prerequisites](service.md) for Linux amd64, Node 26, dependencies and cached images. Use only
trusted SQL. The [client](replay.cjs) runs inside the disposable container with PostgreSQL on a private Unix socket.

## Claim a booking

Write `claim(text,int) RETURNS text` for `receipts(id text PRIMARY KEY, units int NOT NULL CHECK (units > 0))`. Store a
missing ID and return `new`. An existing ID must keep its original units. Return `repeat` for the original payload or
`conflict` for different units. The caller debits stock only on `new`, inside the same Repeatable Read transaction.
Leave transaction control and stock to the caller. Try your solution before reading the example.

<details>
<summary>One solution</summary>

```sh
cat > harbour-replay.sql << 'SQL'
CREATE FUNCTION claim(text,int) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO receipts VALUES ($1,$2) ON CONFLICT (id) DO NOTHING;
    IF FOUND THEN RETURN 'new'; END IF;
    IF EXISTS (SELECT FROM receipts WHERE id=$1 AND units=$2) THEN RETURN 'repeat'; END IF;
    RETURN 'conflict';
END
$$;
SQL
./fieldwork/run.sh replay 17.12 harbour harbour-replay.sql
./fieldwork/run.sh replay 18.7 harbour harbour-replay.sql
```

</details>

## Read the trace

1. The test socket withholds the COMMIT response and closes once it has buffered the CommandComplete frame. Only the
   injector can inspect those bytes. The caller sees an unknown outcome. On a separate primary connection, check the ID,
   payload and remaining stock. Replay the same request and then change its units. Both must leave 97 and one original
   receipt. An absent receipt during a real disconnect could mean the first writer is still running. Reuse the key and
   let the unique constraint arbitrate. Keep receipts for the full replay window.
2. The second key requests 101. The stock check fails with 23514. Confirm the earlier receipt rolls back too. Retrying
   unchanged cannot fix this request. The next submission uses two units.
3. After each stock read and claim, a competing session can increment the stock revision and commit. The stale writer
   gets 40001. Follow ROLLBACK, disconnect, sleep and a fresh BEGIN through revisions 0, 1 and 2. A partial retry would
   lose the claim or reuse a stale decision. Stop after three failures and check that only the revision changed.
4. For this exercise only 40001 triggers automatic retry. The two backoff windows are 10–19 and 20–39 ms. The test
   supplies reproducible draws in place of Math.random. Compare requested sleeps of 12 and 35 ms with 15 and 20 ms on a
   fresh submission that succeeds at revision 5. Predict the two receipts and 95 remaining units before
   [crash recovery](replay.sh). A separate psql check reads both tables after restart. This proves persistence across a
   database crash inside the container. External side effects need their own delivery protocol.

## Independent replay

Close the guide and write `depot.sql`. Run `./fieldwork/run.sh replay 18.7 depot depot.sql` and repeat on 17.12. The
first request now takes eight units. Record the receipts, balance, revision and remaining retry budget at each step.
Explain which failures permit a fresh attempt and which require reconciliation or corrected input. The
[checks](../tests/replay.sh) include another solution and rejected submissions.
