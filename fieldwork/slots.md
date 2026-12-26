# When will a stalled till lose its place?

A reporting standby and a receipt feed each stop after sale 1. Sales continue on the primary. Predict which consumer can
recover the missing receipts from a fresh copy and whether a green disk dashboard guarantees a safe restart.

Cache both images as in the [backup rehearsal](operations.md#losing-the-order-server). The [driver](slots.sh) runs each
incident in its own offline container with a 90 second deadline. Only the primary's WAL uses the separate 224 MiB
temporary volume. The primary sets `max_slot_wal_keep_size` to 64 MiB. These limits leave room to observe slot loss
without filling the volume. All servers and files disappear on exit.

## Page the operator

Write `alert(safe_bytes bigint) RETURNS text` for the primary's `pg_replication_slots.safe_wal_size`. Return `clear`
above 32 MiB, `warn` from one byte through 32 MiB, `critical` at zero or below and `lost` for NULL. This last rule
assumes the finite limit in this drill. With unlimited retention NULL can also mean no configured bound. Check
`wal_status` and `invalidation_reason` before declaring loss.

Run trusted SQL from the repository root.

```sh
for release in 17.12 18.7; do
    ./fieldwork/run.sh slots "$release" physical alert.sql || exit 1
    ./fieldwork/run.sh slots "$release" logical alert.sql || exit 1
done
```

<details>
<summary>Example threshold function</summary>

```sh
cat > alert.sql << 'SQL'
CREATE FUNCTION alert(safe_bytes bigint) RETURNS text LANGUAGE sql AS $$
    SELECT CASE WHEN safe_bytes IS NULL THEN 'lost' WHEN safe_bytes <= 0 THEN 'critical'
                WHEN safe_bytes <= 33554432 THEN 'warn' ELSE 'clear' END
$$;
SQL
```

</details>

## Reconstruct the outage

1. Check each inactive slot's `restart_lsn`. Subtract it from the current insertion position to measure the WAL span in
   bytes. Compare that span with the change in free KiB from `df`. Allocation and recycling operate on whole segments. A
   52 MiB burst of logical messages also carries record overhead. Explain why the two deltas differ.
2. Compare `catalog_xmin` and its age in transactions across the sales. The logical decoder still needs old catalog
   versions to interpret WAL. Its horizon stays fixed while the age increases. The physical standby has feedback off and
   shows no catalog horizon here. What could prevent vacuum cleanup even when disk space looks comfortable?
3. Divide the drop in free KiB by elapsed seconds through the warning sample. Divide remaining KiB by that rate. Compare
   your result with `disk_seconds`. The forecast assumes continued allocation at that burst rate on temporary memory.
   Segment reuse, checkpoints and workload changes can move it sharply. Which alarm would you act on first?
4. After another 48 MiB burst, match the critical reading to the still pinned restart position. A checkpoint enforces
   the retention cap. Find `lost`, `wal_removed` and the cleared restart position. Explain why a negative budget before
   the checkpoint and a lost slot afterwards require different responses.
5. Compare the client ledger with each rebuilt consumer. The driver drops the invalid slot and seeds a fresh streaming
   standby with `pg_basebackup` or opens a fresh `test_decoding` stream. Sale 4 tests new delivery. Which IDs can you
   prove are present in the standby? Which events never reached the logical client? A new slot starts at a new
   consistent point. Reconcile the gap against a durable event source before claiming continuity. A current table
   snapshot alone cannot reconstruct deleted or overwritten events.

Keep both sets of samples, your calculation and your proposed escalation and recovery actions. For a fresh attempt,
change the warning budget on paper and explain how much response time the observed burst would leave.
