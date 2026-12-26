# Which parcel version did the reader see?

A dispatcher still sees a parcel marked ready after a colleague sent it. Reconcile the two reports with the actual heap
page. Use the [cached images](operations.md#two-server-terminal-labs) from the repository root. The [driver](heap.sh)
installs pageinspect and pg_visibility in a disposable cluster. Submit only trusted SQL. This superuser session can read
raw bytes, including rows hidden from ordinary queries.

## Predict and submit

At harbour, parcels 1–3 start ready in `parcels(id integer PRIMARY KEY, note text)`. They share block zero with room to
spare. Autovacuum is disabled here. After initial vacuum a Repeatable Read transaction reads every parcel. Other
transactions change note 1 to sent, renumber 2 to 20, then attempt to mark 3 lost and roll that change back. Predict the
keys, notes and tuple locations each reader will see. Sketch the line pointers after each write. Which versions can
vacuum remove while the first reader stays open? When can an index-only scan avoid the heap?

Submit two persistent views. Fresh sessions compare the full results including duplicates at five checkpoints.

- `slots(lp,state,offset_or_target,bytes,creator,updater,link)` returns every line pointer in block zero, even empty
  ones. Report its number, numeric flag, raw offset, length, tuple xmin, xmax and header t_ctid. Preserve NULLs.
- `bits(visible,frozen)` returns one row with the page's all-visible and all-frozen visibility map bits.

## Worked harbour run

```sh
cat > harbour-heap.sql << 'SQL'
CREATE VIEW slots AS
SELECT lp,lp_flags AS state,lp_off AS offset_or_target,lp_len AS bytes,
       t_xmin AS creator,t_xmax AS updater,t_ctid AS link
FROM heap_page_items(get_raw_page('public.parcels',0));
CREATE VIEW bits AS
SELECT all_visible AS visible,all_frozen AS frozen
FROM pg_visibility_map('parcels',0);
SQL
./fieldwork/run.sh heap 17.12 harbour harbour-heap.sql
./fieldwork/run.sh heap 18.7 harbour harbour-heap.sql
```

1. **Baseline.** The 24-byte page header and three four-byte pointers end at lower = 36. Tuple storage starts at upper
   and runs toward special = 8192. The gap is free space. A SQL ctid such as (0,1) names block and slot. A normal
   pointer (1) supplies the byte offset and tuple length. Tuple bytes can move while the slot stays put.
2. **Changed.** Match the printed transaction IDs to the headers. Slot 1's xmax matches slot 4's xmin. Its t_ctid links
   to (0,4). Updating an unindexed note on the same page permits HOT. Find HEAP_HOT_UPDATED on the predecessor and
   HEAP_ONLY_TUPLE on its successor. Changing the indexed key needs a new index entry even with space here. Follow 2 to
   5 and compare both flags. Try reporting each slot's own address as its link. That fails after the updates.
3. **Rollback and snapshots.** Slot 6 has the aborted creator. Slot 3 still shows its updater's ID, but
   HEAP_XMAX_INVALID tells you to ignore it. A nonzero xmax alone cannot establish deletion. Compare the fresh scan with
   both retained reads. The old reader keeps keys 1–3 and their original notes and ctids even as header xmax changes. It
   took its snapshot before either commit. The fresh scan sees sent, key 20 and the unchanged third parcel. Raw page
   inspection bypasses snapshot filtering.
4. **Retained and pruned.** Vacuum can discard the aborted version immediately. It preserves both committed predecessors
   until the old reader finishes here. After the reader exits, another vacuum leaves a redirect (2) at slot 1 whose
   offset now names slot 4. The original index entry can still reach that tuple. Slot 2 becomes unused (0) after index
   cleanup. Compare upper and the offsets. Avoid using ctid as a durable parcel identifier.
5. **Frozen.** Read HEAP_XMIN_FROZEN in the combined flags. The original xmin remains printed while PostgreSQL treats
   the insertion as old enough to be visible across transaction ID wraparound. The invalid xmax may be cleared. Compare
   the final logical rows and ctids with the fresh scan.
6. **Heap fetches.** The probe discourages sequential and bitmap scans for `SELECT id FROM parcels ORDER BY id`. Compare
   the executed Index Only Scan at each step. Baseline and pruned pages are all-visible with zero heap fetches even
   before freezing. Writes clear visibility and the retained reader delays its restoration. Count heap checks while the
   bit is clear. These can exceed returned rows because old index entries remain. A heap fetch can hit a shared buffer.
   The all-frozen bit lets vacuum skip further freezing work on that page.

## Independent depot run

Close the solution and implement the contract for eight starting parcels. Run
`./fieldwork/run.sh heap 18.7 depot depot.sql` and repeat on 17.12. Save the release, site, predictions, SQL, commands,
exit statuses, both readers' results, five page and plan samples and explanation. A reviewer should require an ID-by-ID
account of both committed updates and the rollback, proof of which slots vacuum reclaimed and when, and an explanation
of both bits against measured fetches. Reject conclusions drawn from a plan name alone.

Check `docker ps -a --filter name=NAME` with the printed name after success or failure and save the empty listing. Rerun
for a fresh cluster. See the [checks](../tests/heap.sh) and pageinspect for
[17](https://www.postgresql.org/docs/17/pageinspect.html) and [18](https://www.postgresql.org/docs/18/pageinspect.html).
