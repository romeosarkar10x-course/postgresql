# Which receipt can the till promise?

The till prints a receipt when COMMIT returns. A customer then checks the sale through a regional read service. Predict
whether an acknowledgement guarantees that the sale is visible there and whether every printed receipt will survive loss
of the primary.

Cache both Docker images as in the [backup rehearsal](operations.md#losing-the-order-server). The [driver](quorum.sh)
runs four servers on private Unix sockets in one offline container with a 90 second deadline. All data lives in
temporary memory. These controlled pauses and process failures model replication behavior only. They give no estimate of
production disk or network latency.

## Choose the read route

The primary streams directly to relay and west. Relay also streams to leaf. West is reserved for reporting and recovery.
For customer reads prefer leaf, then relay, then the primary. Write a function
`route(required pg_lsn, leaf pg_lsn, relay pg_lsn) RETURNS text` returning `leaf`, `relay` or `primary`. The first
position is a flush watermark sampled on the primary after commit. The other two are replay positions on the same
timeline. A replica qualifies only if both positions are known and it has replayed through that watermark. Try equality,
unknown positions and the boundary from `0/FFFFFFFF` to `1/0` before using trusted SQL from the repository root.

```sh
for release in 17.12 18.7; do
    ./fieldwork/run.sh quorum "$release" harbour route.sql || exit 1
    ./fieldwork/run.sh quorum "$release" depot route.sql || exit 1
done
```

<details>
<summary>Example route</summary>

```sh
cat > route.sql << 'SQL'
CREATE FUNCTION route(required pg_lsn, leaf pg_lsn, relay pg_lsn) RETURNS text LANGUAGE sql AS $$
    SELECT CASE WHEN leaf >= required THEN 'leaf' WHEN relay >= required THEN 'relay' ELSE 'primary' END
$$;
SQL
```

</details>

## Reconcile the observations

1. West runs a long report while the primary updates all 500 history rows at harbour or 1,200 at depot and vacuums. With
   feedback off, find SQLSTATE 40001 and the snapshot conflict counter. WAL cleanup needs versions the report can still
   see. The 100 ms streaming delay limits how long replay can fall behind to accommodate conflicts. With feedback on,
   match the report's snapshot horizon to the primary sender's `backend_xmin`. Explain why the report survives replay
   and why `pgstattuple` now finds one dead version per row after vacuum. Record their total bytes. The driver
   explicitly cancels this second report (57014), waits for the horizon to advance and vacuums again. Reusable space can
   grow without the heap file shrinking. Would you bound report duration or accept more retained tuples?
2. Compare the four client COMMIT timings. For sales 1–3, `synchronous_commit=remote_apply` waits for replay by the
   selected direct standbys. Ordinary `on` with synchronous standbys waits for remote flush. The driver pauses relay
   replay and keeps each observed `SyncRep` wait open for at least another 200 ms after west shows the receipt. Compare
   elapsed times with these waits before drawing conclusions from a single sample.

    | Sale | Standby rule                        | What lets the till proceed?                                         |
    | ---- | ----------------------------------- | ------------------------------------------------------------------- |
    | 1    | `FIRST 1 (relay, west)`             | Relay resumes. It still has priority while connected and streaming. |
    | 2    | `ANY 1 (relay, west)`               | West applies the sale while relay stays paused.                     |
    | 3    | `ANY 2 (relay, west)`               | Both apply. Leaf cannot substitute for a direct voter.              |
    | 4    | Same rule, transaction uses `local` | A local flush suffices even with both senders disconnected.         |

3. After sale 2, compare `leaf_received` with the `relay` and `leaf` replay positions and the `required` watermark. Leaf
   receives WAL through the paused relay while both still show sale 1. Resume relay alone and then leaf. Check that
   every routed read sees sale 2 in a new snapshot. Explain why routing on receipt of WAL would expose stale results. A
   later watermark can wait for extra work. After promotion, validate timeline ancestry before reusing any old
   watermark.
4. The driver stops all replicas before sale 4, immediately stops the primary after acknowledgement and promotes west.
   Compare the independent client ledger to the exact surviving IDs. Which receipt is missing? The old primary is
   unavailable throughout recovery. A local commit could still exist on its storage. Explain why waiting for `ANY 2`
   would have prevented that acknowledgement during the outage, and why west's eventual copy of sale 1 was never
   guaranteed by the first acknowledgement alone.

Keep your predictions, SQL, timing and position logs and a recommendation for the till. For a fresh attempt, reject a
strict comparison at equality and defend a policy for losing one direct standby while the regional service stays up.
