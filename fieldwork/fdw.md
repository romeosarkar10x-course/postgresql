# Which dispatch receipts survived?

The desk records a shipment in its journal and sends its ID to two depots. Before running the lab, predict where the fee
join will execute, what a second read will see and which receipts can survive a failed commit. Keep the plans and the
three counts after restart as evidence.

With both [pinned images](../manual/postgres-image.sh) cached, run from the repository root.

```sh
./fieldwork/run.sh fdw 17.12
./fieldwork/run.sh fdw 18.7
```

The [runner](fdw.sh) uses one temporary cluster per run. Two foreign servers reach separate databases over private
loopback TCP. Each has its own connection and transaction. They share a postmaster, so the lab cannot measure WAN
latency or independent host outages. Docker removes the container and temporary data on exit.

## Trace the request

The local clerk has INSERT on the foreign orders table. Both user mappings connect as courier using disposable SCRAM
credentials. Which layer needs repair for each rejection?

- A wrong west password fails remote login. Correct the mapping and retry on a fresh connection.
- The courier can read orders and insert receipts. The remote orders grant still prevents the clerk from adding orders.
  Keep that restriction and have the source owner restore missing orders.
- Port 1 refuses the TCP connection before authentication. Restore the server endpoint. Changing the mapping cannot
  repair an unreachable listener.

Read both executed plans for this report, replacing east.fees with the identical west.fees for the second run.

```sql
EXPLAIN (ANALYZE, VERBOSE, COSTS OFF, TIMING OFF)
SELECT
    id,
    cents
FROM
    east.orders
    JOIN east.fees USING (id);
```

On one server with one mapping the planner can send the join in a single Remote SQL statement. The lab enables
`use_remote_estimate` to cost the remote path. Across servers, find the local join above two scans and count how many
rows each sends. Both sorted reports must agree on all 999 rows. Explain why a timing difference alone cannot show where
the join ran.

## Decide when to replay

Track local journal and east receipt counts in a READ COMMITTED transaction. After the opening read, another session
commits shipment 39 to both. The local statement snapshot advances while the open remote transaction keeps its
REPEATABLE READ snapshot. Expect `0|0`, then `1|0`, then `1|1` in a new transaction. The runner clears this example.

Shipment 40 tests explicit rollback and then loss of an established connection. The runner terminates the west backend
after both inserts and forces another read before commit. Reconnect and check all three counts. Contrast this with the
next two attempts, where the error arrives during remote COMMIT.

| Shipment | Missing order | Possible surviving receipt |
| -------- | ------------- | -------------------------- |
| 41       | east          | west                       |
| 42       | west          | east                       |

Both foreign keys are deferred. Each attempt fails with SQLSTATE 23503. With serial commits and the same mappings, the
first server can commit before the second rejects its shipment. The mirrored inputs expose both positions without
requiring a particular server to go first. There is no distributed prepare phase here. After restart the journal is
empty and one depot still has a receipt. Identify its shipment from the table before reading the repair.

The approved manifest contains 41 and 42. The owner restores the missing orders. Replay both IDs into each receipt table
and the journal with `ON CONFLICT DO NOTHING`. Each row consists solely of a unique shipment ID. With a payload, compare
its contents before accepting an existing key. Run the repair twice and verify the exact IDs directly in each database.
Explain why a client error alone cannot authorize a blind retry of a charge.

Run `sh tests/fdw.sh` to check both releases and cleanup. Compare the transaction and optimization sections in the
[17 manual](https://www.postgresql.org/docs/17/postgres-fdw.html) and
[18 manual](https://www.postgresql.org/docs/18/postgres-fdw.html).
