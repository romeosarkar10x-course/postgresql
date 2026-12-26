# Which stock count survives?

A harbour clerk records two deliveries while another clerk opens a correction and leaves it pending. Track one heap page
from shared buffers to crash recovery. Use the [cached images](operations.md#two-server-terminal-labs) from the
repository root. The [driver](wal.sh) uses a new, network-isolated tmpfs cluster, verifies the private socket and data
directory and stops that copy in immediate mode. Submit only trusted superuser SQL. Never run this fault on a shared
server.

## Predict and submit

Harbour starts with one row in `stock(units)`, holding 40. Predict when block zero becomes clean, when it disappears
from shared buffers and which write needs an image. After a checkpoint, eviction and two scans, each delivery adds three
units in its own transaction. Between deliveries another session inserts a separate row with -1 in an open transaction.
Predict which rows that session can see immediately and which a fresh session will see after restart.

The driver installs pg_buffercache and pg_walinspect. Submit two persistent views. Independent sessions compare all
rows, including duplicates, as the page state and recorded ranges change.

- `resident(buffer_id,dirty)` returns the buffer ID and boolean dirty flag for stock's main fork block zero only while
  resident. Use the current database, default tablespace and physical file number.
- `changes(stage,lsn,bytes,image_bytes)` reads `spans(stage text,lo pg_lsn,hi pg_lsn)`. Return each stock block zero HOT
  update's stage, start LSN, total record length and image length (zero when absent) over each recorded range.

## Worked harbour run

```sh
cat > harbour-wal.sql << 'SQL'
CREATE VIEW resident AS
SELECT bufferid AS buffer_id,isdirty AS dirty FROM pg_buffercache
WHERE reldatabase=(SELECT oid FROM pg_database WHERE datname=current_database())
  AND reltablespace=(SELECT oid FROM pg_tablespace WHERE spcname='pg_default')
  AND relfilenode=pg_relation_filenode('stock') AND relforknumber=0 AND relblocknumber=0;
CREATE VIEW changes AS
SELECT stage,start_lsn AS lsn,record_length AS bytes,block_fpi_length AS image_bytes
FROM spans CROSS JOIN LATERAL pg_get_wal_block_info(lo,hi,false)
WHERE relfilenode=pg_relation_filenode('stock') AND relforknumber=0 AND relblocknumber=0
  AND resource_manager='Heap' AND record_type='HOT_UPDATE';
SQL
./fieldwork/run.sh wal 17.12 harbour harbour-wal.sql
./fieldwork/run.sh wal 18.7 harbour harbour-wal.sql
```

1. Match the inserted dirty buffer to the clean one after `CHECKPOINT`. A dirty page has changes awaiting writeback.
   Compare the checkpoint record LSN with its redo pointer, where crash replay must begin. The driver saves the heap
   file at this point. Eviction targets just the clean stock buffer. Confirm the empty view, then find a clean buffer
   after reload. Buffer IDs identify slots and may change.
2. Compare the scan node's shared reads and hits in `EXPLAIN (ANALYZE,BUFFERS)`. One read then one hit means PostgreSQL
   fetched a block from the filesystem and then reused its own copy. The OS may satisfy a read from memory. This
   filesystem is tmpfs. Neither counter establishes physical disk traffic, and eviction leaves OS caches alone.
3. Each delivery is bracketed by `pg_current_wal_insert_lsn()` calls. Match the start LSN in each view row to the
   `HOT_UPDATE` line in `pg_waldump -s LO -e HI`, ignoring leading zeroes. Compare the total in `len (rec/tot)` with
   `bytes`. The range includes a separate COMMIT record and may include alignment padding. The correction occurs between
   ranges. Do not subtract endpoints to get the update length.
4. On harbour the first update has the FPW marker and 96 image bytes within a 161-byte record. With full_page_writes on,
   the first change to this page after the checkpoint carries an image to protect against torn pages. The empty hole can
   be omitted. The second update on that same page carries zero image bytes in a 69-byte record. Predict how another
   intervening checkpoint would change the result.
5. The pending writer saw -1 and 43. A separate reader sees only 46 after both commits. Synchronous commit has flushed
   WAL through the second interval, including the earlier pending insert. The heap file still matches the checkpoint
   copy byte for byte, and the buffer is dirty. Immediate shutdown skips a shutdown checkpoint. Match `redo starts at`
   to the recorded redo pointer, find `redo done at` and verify the sole recovered row is 46. Replay can restore an
   inserted tuple whose transaction never committed. MVCC keeps that tuple invisible. This simulates a server crash with
   surviving files. Losing the tmpfs itself would lose both data and WAL.

## Independent depot run

Close the solution. Depot starts at 125 and adds 11 twice. Run `./fieldwork/run.sh wal 18.7 depot depot.sql` and repeat
on 17.12. Save predictions, SQL, commands, versions, exits, buffer samples, checkpoint positions, both WAL ranges and
decodes, writer and reader observations and the restart log. A reviewer should require an explanation of the read and
hit counts, the image size change and why flushed WAL can include invisible rows. Try reporting only the first update
and explain the rejection.

Save the empty listing from `docker ps -a --filter name=NAME` with the printed container name after success or failure.
Rerun to start fresh. See the [checks](../tests/wal.sh) and WAL configuration notes for
[17](https://www.postgresql.org/docs/17/wal-configuration.html) and
[18](https://www.postgresql.org/docs/18/wal-configuration.html).
