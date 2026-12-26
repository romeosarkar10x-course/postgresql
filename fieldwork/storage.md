# Where did the receipt bytes go?

The dispatch desk doubled the length of each scanned receipt. After vacuum the files still look large. Account for the
space and show which bytes PostgreSQL can reuse. Work from the repository root with
[both pinned images](operations.md#two-server-terminal-labs) cached. Allow 1792 MiB of Docker memory for this drill. The
[runner](single.sh) adds a private 1088 MiB tmpfs at `/store` to the usual offline workspace. Use only trusted SQL in
this disposable superuser session. Never edit live database files.

## Predict and submit

The [driver](storage.sh) creates an unlogged heap `spool` in tablespace `archive`. After loading your views, it
truncates the empty spool, inserts 131,073 plain 5,000-byte values at harbour and vacuums. These builds use 8 KiB pages
and 1 GiB segments. Predict how many pages fit in each file and whether a relation OID identifies its filename.

In the default tablespace, `receipts(id,label,memo,scan)` holds 128 parcels at harbour. Each has a six-byte label and
two repetitive 12,000-byte strings. The memo allows pglz compression. The scan uses EXTERNAL storage. Predict what
happens to each value, then to file sizes and dead chunks when every scan is replaced by a string twice as long and the
table is vacuumed. Autovacuum is disabled for these tables so you can observe the intermediate state.

Submit two persistent views. The grader compares complete rows including duplicates in fresh sessions.

- `files(fork,segment,path,bytes)` lists the spool's two main segments and its fsm, vm and init files. Use lowercase
  fork names, zero-based segment numbers, paths relative to the data directory and individual file sizes in bytes.
- `sizes(field,logical,stored,compression)` reports label, memo and scan separately for receipt 1. Give the decoded byte
  length, stored datum size from PostgreSQL and compression method or NULL. The view must track replacements.

## Worked harbour run

```sh
cat > harbour-storage.sql << 'SQL'
CREATE VIEW files AS
SELECT fork,segment,path,(pg_stat_file(path)).size AS bytes
FROM (VALUES ('main',0,''),('main',1,'.1'),('fsm',0,'_fsm'),
             ('vm',0,'_vm'),('init',0,'_init')) AS f(fork,segment,suffix)
CROSS JOIN LATERAL (SELECT pg_relation_filepath('spool') || suffix AS path) AS p;

CREATE VIEW sizes AS
SELECT field,octet_length(v) AS logical,pg_column_size(v) AS stored,
       pg_column_compression(v) AS compression
FROM receipts CROSS JOIN LATERAL
     (VALUES ('label',label),('memo',memo),('scan',scan)) AS x(field,v)
WHERE id=1;
SQL
./fieldwork/run.sh storage 17.12 harbour harbour-storage.sql
./fieldwork/run.sh storage 18.7 harbour harbour-storage.sql
```

1. Match the tablespace OID to the link under `pg_tblspc`. The runner resolves it to `/store/archive` and checks file
   lengths with Linux `stat`. Find the version directory, database OID and current filenode in the path. TRUNCATE
   assigned a new filenode while preserving the relation OID. Compare this with the `base` paths for receipts and its
   TOAST heap.
2. Only one plain spool tuple fits per page. Segment zero has no suffix and holds 131,072 pages. The remaining page
   occupies 8,192 bytes in `.1`. Try substituting `pg_relation_size('spool')` for each file size. That returns the whole
   main fork across both segments. Each fork has its own segment numbering.
3. The free space map (`_fsm`) records approximate room for inserts. The visibility map (`_vm`) tracks all-visible and
   all-frozen pages so scans and vacuum can skip work. Vacuum populates these maps here. The zero-byte `_init` is a real
   file. After a crash PostgreSQL can restore the unlogged heap from this empty template. An ordinary logged table has
   no initialization fork.
4. The short inline label takes seven bytes including its header. The compressed memo stays inline. The scan moves out
   of line without compression, leaving a pointer in the heap. Its stored size reports the external payload, excluding
   the pointer and chunk overhead. The driver follows `reltoastrelid` and verifies one distinct chunk ID per receipt
   with exactly the scan bytes in aggregate. A compression method alone cannot prove placement.
5. Compare the main heap, TOAST main fork and total (including indexes and auxiliary forks). Replacing scans writes new
   chunks while old versions still occupy space. Compare baseline live chunks with dead chunks after update in the TOAST
   heap's `pgstattuple` report. With no old snapshots, ordinary `VACUUM (TRUNCATE FALSE)` removes those dead versions
   and makes room for reuse. Live chunks stay and free bytes rise within the same TOAST file length. Ordinary vacuum can
   sometimes release empty tail pages when truncation is enabled.

## Independent depot run

Close the example. Solve the same contract from scratch for 131,079 spool rows and 192 receipts with 16,000-byte
starting strings. Run `./fieldwork/run.sh storage 18.7 depot depot.sql` and repeat on 17.12. Save release, site,
predictions, commands, SQL, exit statuses and all three samples. A reviewer should require a path resolved to the
correct tablespace, segment arithmetic, an explanation of each fork and evidence distinguishing compressed bytes,
external chunks and reusable space. Reject claims of disk reclamation based solely on dead tuple counts.

Check `docker ps -a --filter name=NAME` with the printed container name and keep the empty listing. Each run removes its
cluster and tablespace even on a failed comparison. Rerun to reset. See the [checks](../tests/storage.sh) and physical
storage chapters for [17](https://www.postgresql.org/docs/17/storage.html) and
[18](https://www.postgresql.org/docs/18/storage.html).
