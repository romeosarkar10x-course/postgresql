# Can a till replay a credit safely?

The till sends two credits in one transaction. The reporting process dies after writing just one. On retry it commits
both, then loses its connection before acknowledging receipt. Predict the number of visible credits after each failure.

Cache both images as in the [backup rehearsal](operations.md#losing-the-order-server). The [driver](cdc.sh) starts two
clusters on private sockets in one offline container. The runner removes both clusters on exit and limits each attempt
to 90 seconds.

## Decide whether to replay

Write `should_apply(saved pg_lsn, incoming pg_lsn) RETURNS boolean` in `offset.sql`. Only the first argument can be
NULL. Accept the first commit and any strictly newer commit on this single ordered stream. Predict the answers for equal
positions, a retry behind the checkpoint and a move from `0/F` to `0/10`. Run trusted SQL from the repository root.

```sh
for release in 17.12 18.7; do
    ./fieldwork/run.sh cdc "$release" harbour offset.sql || exit 1
    ./fieldwork/run.sh cdc "$release" depot offset.sql || exit 1
done
```

<details>
<summary>Example offset decision</summary>

```sh
cat > offset.sql << 'SQL'
CREATE FUNCTION should_apply(saved pg_lsn, incoming pg_lsn) RETURNS boolean LANGUAGE sql AS $$
    SELECT saved IS NULL OR incoming > saved
$$;
SQL
```

</details>

## Reconcile the change stream

1. Match the interrupted position to the next `applied` line. The consumer peeks at one complete transaction using
   `pg_logical_slot_peek_changes`. The driver kills the apply client after its first insert. Verify that neither a
   partial credit nor an offset survived. Why would consuming the slot first risk losing both credits?
2. Compare the saved commit with the replication origin after the reporting server restarts. The consumer writes the
   credits and offset in one transaction and sets the remote origin position just before commit. Its slot still offers
   the same transaction. Match the skipped duplicate to the confirmed position after `pg_logical_slot_get_changes`.
   Check that a later commit still lands. Sum the four credits at each site. What would equality in your predicate cost?
3. Explain the limits of this consumer. It parses the two integer inserts in this exercise using `test_decoding`, takes
   the commit position from the stream and assumes one worker. A general consumer must handle arbitrary transaction
   sizes and types, validate stream identity across failover and coordinate concurrent writers.

## Repair the sales subscription

The second feed uses native logical replication. Keep a ledger of the expected IDs and target partitions at each step.

1. Compare the initial copy against both source shops. The publication selects shop 1 and omits `private`. Check why the
   subscriber shows its local default. With `publish_via_partition_root`, the root filter applies and the subscriber can
   route by ID even though the publisher partitions by shop.
2. Find the error when the eastern partition loses replica identity. The filter needs the old shop for updates. Restore
   the key, follow IDs 1 and 2 across the filter boundary and explain which should disappear. Check the new amount for
   the surviving sale.
3. Adding `fee` to the table and publication disables apply on the stale subscriber. Match the logged error to the
   repair and identify the partition receiving sale 3. Which side would you expand first during a planned change?
4. The reporting desk inserts a local sale 4 worth 999. The source sends a fee update and sale 4 worth 40 together.
   Compare the duplicate key error on 17.12 with `insert_exists` on 18.7. The driver checks that the fee stayed NULL,
   removes the synthetic local row under a source-wins policy and resumes apply. Explain what skipping that transaction
   would lose. Keep the final sorted rows and compare every published field with the filtered source.
5. Writes are now quiescent. The subscriber sequence still starts at 1. Explain why you need the publisher high-water
   mark even if the largest copied ID is smaller. Verify the first generated value after `setval`. Before allowing local
   writes in a real cutover, fence the old writer and account for outstanding allocations on both sides.
