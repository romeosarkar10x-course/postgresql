# Why did the ticket index grow?

A depot adds tickets between existing numbers and clears old work. Measure which pages split and how duplicate queue
keys share space. Use the [cached images](operations.md#two-server-terminal-labs) from the repository root. The
[driver](btree.sh) installs pageinspect and amcheck in a disposable cluster. Only submit trusted SQL. This superuser
session can inspect raw data.

## Predict and submit

Harbour starts with 12,000 even ticket IDs from 2 through 24,000. Two B-trees on `tickets(id)` use fillfactor 90
(`dense`) and 60 (`roomy`). A separate table `queues(id,lane)` holds the same IDs with lane = id modulo 8. Its two
indexes on lane differ only in deduplicate_items, on for `packed` and off for `plain`. Predict the leaf count ranking,
where posting lists will appear and whether the root will need another level.

Both tables gain IDs 7, 15, …, 23,999, then lose multiples of ten. Autovacuum is off. The driver vacuums both with index
cleanup enabled. Which index should gain the most leaves? How will the lane distribution change?

Use `trees(idx)`, a view listing the four index names. Submit two persistent views with one row per item described
below. Fresh sessions check all rows and duplicates after the build and again after churn.

- `links(idx,blkno,prev,nxt,free_size)` reports every leaf's index name, block number, left and right sibling blocks and
  free bytes. Preserve zero at the edges.
- `postings(idx,blkno,itemoffset,tids)` reports only posting list tuples, with the full ordered array of heap TIDs.

## Worked harbour run

```sh
cat > harbour-btree.sql << 'SQL'
CREATE VIEW links AS
SELECT idx,blkno,btpo_prev AS prev,btpo_next AS nxt,free_size
FROM trees
CROSS JOIN LATERAL generate_series(1,pg_relation_size(idx::regclass)/8192-1) b(n)
CROSS JOIN LATERAL bt_page_stats(idx,n)
WHERE type='l';
CREATE VIEW postings AS
SELECT idx,blkno,itemoffset,tids FROM links
CROSS JOIN LATERAL bt_page_items(idx,blkno)
WHERE tids IS NOT NULL;
SQL
./fieldwork/run.sh btree 17.12 harbour harbour-btree.sql
./fieldwork/run.sh btree 18.7 harbour harbour-btree.sql
```

1. Start after metapage zero and divide main fork bytes by the pinned 8192-byte block size. Follow `nxt` from `prev=0`
   and check that each successor points back. Compare the chain with block order after churn. New pages can sit between
   older siblings in key order. On each non-rightmost leaf, item one holds the high key bounding that page. Skip it when
   counting data entries.
2. In the harbour run, dense starts with 33 leaves and roomy with 50. Compare total free bytes and free bytes per leaf.
   Lower fillfactor leaves room at build time for later inserts. Dense grows to 65 leaves as inserts split full pages
   and the parent takes new downlinks. Roomy stays at 50. Deleting and vacuuming later can free space inside those
   pages. Fillfactor is a target during build and right-edge growth. Occupancy can change later.
3. Height counts levels including the leaves. Compare the metapage root level plus one with the reported height. Both
   trees stay two levels tall here. The existing root has room for the new downlinks. A root split would add another
   level. The driver checks the actual root page and runs `bt_index_parent_check` with heap coverage and root descent
   enabled. This stronger check can block writers. Run it here on the idle disposable copy.
4. Even IDs initially use lanes 0, 2, 4 and 6. Every new ID enters lane 7. Equal lane keys can share one index tuple
   with a sorted array of heap locations. Read the printed lengths and first three TIDs. Several bounded lists can serve
   one key. Packed starts with 11 leaves against plain's 33. After churn compare the posted total with 12,600 live rows.
   Some tuples still carry a single TID because deduplication during insertion is lazy. The driver expands lists, uses
   the heap TID for singles and checks the complete multiset against each heap. It also checks every logical row against
   the generated manifest. Try truncating each list to one TID in the submission.

## Independent depot run

Close the solution. Use 18,000 even IDs through 36,000, lane = id modulo 13 and inserts through 35,999. Run
`./fieldwork/run.sh btree 18.7 depot depot.sql` and repeat on 17.12. Save predictions, commands, SQL, versions, exit
statuses, both page samples and the verification output. A reviewer should require a reconstructed split from old and
new links, a comparison of growth and slack against height, and a reconciliation of posted and single TIDs with the live
count. Explain why the depot inserts distribute differently across lanes.

Save the empty listing from `docker ps -a --filter name=NAME` with the printed container name after success or failure.
Rerun for a fresh copy. See the [checks](../tests/btree.sh) and B-tree implementation notes for
[17](https://www.postgresql.org/docs/17/btree.html#BTREE-IMPLEMENTATION) and
[18](https://www.postgresql.org/docs/18/btree.html#BTREE-IMPLEMENTATION).
