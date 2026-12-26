# Which copy can you trust?

The till has one B-tree on receipt ID. A page read fails. Can you reconstruct the lost information from the rest of the
database? Predict which checks will fail if the unreadable page holds an index key and which will fail if it holds a
sale.

Cache both Docker images as in the [backup rehearsal](operations.md#losing-the-order-server). Run from the repository
root with trusted SQL. The [driver](integrity.sh) works only inside a disposable offline container. It creates a new
checksummed cluster with synthetic receipts, shuts it down, saves a cold backup and makes an independent scratch copy.
It verifies shutdown and checksums before changing one byte on that stopped copy. Never apply these file edits to your
own data. For committed SQL mistakes, try the [point-in-time lab](pitr.md).

## Submit a decision

Write a view `decision(action)` that returns exactly one text value, `rebuild` or `restore`. Use the single row in
`evidence(heap_failed boolean, index_failed boolean)` from the two SQL probes. Exactly one probe fails in each exercise.
Choose the least disruptive sufficient repair. Try both fixtures with the same file before reading the example.

```sh
for release in 17.12 18.7; do
    for fault in index heap; do
        ./fieldwork/run.sh integrity "$release" "$fault" decision.sql || exit 1
    done
done
```

<details>
<summary>Example decision</summary>

```sh
cat > decision.sql << 'SQL'
CREATE VIEW decision AS
SELECT CASE WHEN heap_failed THEN 'restore' WHEN index_failed THEN 'rebuild' END AS action
FROM evidence;
SQL
```

</details>

## Make the case for reopening

For each run, keep the file paths, failed block number, four probe results, your decision and the final checks.

1. Compare checksum setup on each release. The driver enables checksums offline on 17.12 and verifies the default on
   18.7. Match the single bad block from `pg_checksums --check` to `pg_relation_filepath` for each relation. Which
   relation owns the block? What would a checksum tell you about an incorrect amount entered through SQL?
2. Compare `verify_heapam` and `bt_index_parent_check` with the table and index runs of `pg_amcheck`. The client calls
   amcheck on the server. These errors occur while reading a page, before its contents can be fully checked. The table
   probe excludes dependent indexes and the index probe omits heap coverage. Explain why two matching errors can still
   describe one damaged block.
3. When only the index fails, `REINDEX INDEX` builds a new file from the intact heap. The driver verifies that only the
   index path changes. When the heap fails, the index alone cannot reconstruct cents. The driver sets the broken copy
   aside, checks the backup and starts a fresh copy of it. No sales arrived after this backup. Explain how later commits
   would change the restore plan. Try always returning `rebuild` and locate the refusal before repair.
4. Check the new heap scan, parent links, root descent and heap coverage through SQL and the client. Compare all IDs and
   amounts in both directions, including duplicates, with 1 through 100 on 17.12 or 1 through 157 on 18.7 and ten cents
   times each ID. Why could a count and total both agree after swapping two amounts? Require zero bad checksums on the
   stopped repaired cluster and on the backup. These checks cover this incident. On a real service, preserve evidence
   and investigate the underlying storage and scope of damage before resuming writes.
