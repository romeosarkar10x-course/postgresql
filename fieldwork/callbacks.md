# Trace parcel scans and recover a WAL marker

Parcels 1, 2 and 3 fit on one heap page. When a dispatcher asks for IDs above 1, which callbacks see parcel 1? Predict
the candidate count and final result separately. Then decide which of two WAL markers recovery should see when a
checkpoint separates them.

Use the [parcel counter prerequisites](pgxs.md#build-and-run) and both cached images. Run from the repository root.

```sh
sh fieldwork/build-pgxs.sh /path/to/archives
./fieldwork/run.sh callbacks 17.12
./fieldwork/run.sh callbacks 18.7
```

Run `sh tests/callbacks.sh` after edits to rebuild with the cached debug servers and check container removal. Supply the
archive directory on a first build. Use only the [disposable runner](callbacks.sh). Each isolated server checks its
version, assertions and temporary data directory. The lab deliberately stops it without a shutdown checkpoint.

## Compare plans and traces

Read the [registrations](callbacks/setup.sql) alongside each plan. Each probe prints EXPLAIN, runs the query and
collects notices. Start with Seq Scan and the sorted result `{2,3}`. Look up the following callbacks in each release's
source archive. Paths under access and executor start in `src/backend`.

1. Follow [feed_next](callbacks/lab_foreign.c) from IterateForeignScan in executor/nodeForeignscan.c. This synthetic
   source returns three virtual slots and an empty slot at EOF. Compare with postgresIterateForeignScan in
   contrib/postgres_fdw/postgres_fdw.c, which can fetch batches over a connection. Our plan leaves the restriction
   local. Find all three IDs in the trace and compare the result with the heap control. On 18 create_foreignscan_path
   takes an extra count of disabled nodes.
2. The [sampling handler](callbacks/lab_methods.c) intercepts NextSampleBlock from access/tablesample/system.c. Compare
   SYSTEM and lab_sample at 100 percent. Block zero supplies all three rows. At zero percent the first callback reports
   end and array_agg returns NULL, printed as an empty line. Why would counting block notices miscount parcels?
3. Only one session loads [ParcelScan](callbacks/lab_custom.c). A planner hook replaces the fixture's sole sequential
   path. Follow PlanCustomPath to CreateCustomScanState and ExecCustomScan. Compare read_slot with SeqNext in
   executor/nodeSeqscan.c. Both use the snapshot and table scan API. ExecScan tests the qualification after the custom
   callback returns each candidate. Explain how three notices produce two IDs.
4. The [table handler](callbacks/lab_methods.c) copies the heap method table and wraps scan_getnextslot. Follow its
   delegate into access/heap/heapam_handler.c and access/heap/heapam.c. Compare the three visible slots and end notice
   with the plain heap result. Why does the plan still say Seq Scan?
5. The [index handler](callbacks/lab_methods.c) wraps GiST amgettuple. For this probe each ID becomes a zero-area box at
   (id,id). The small operator class supports overlap. Inspect gistgettuple in access/gist/gistget.c. It supplies a
   tuple identifier to the index scan, which fetches the heap row. Compare the single hit and result `{2}` with ordinary
   GiST. The runner discourages sequential, index-only and bitmap scans to expose this path on three rows. These
   settings and wrappers are for tracing and give no evidence of a speedup.

## Match the redo record

The [resource manager](callbacks/lab_wal.c) registers experimental ID 128 at preload so recovery can dispatch records
before connections open. Keep the matching library available across restart. Never deploy this experimental ID on a
shared server. Another extension could claim it.

Trace mark from XLogRegisterData through XLogInsert and XLogFlush. Compare the end LSN of parcel 20 with the startup
process's redo line after immediate shutdown and restart. The earlier marker for parcel 10 falls before the checkpoint
redo position. The callback logs a decoded integer only. The record has no transaction visibility rules, and replay can
repeat after another crash. A production design that changes persistent state would need safe repeated application.

For a second run move the checkpoint before both markers. Predict which assertion fails, capture both replay lines from
the failure log and restore the original order. Save both release plans, notice counts, results and LSN pairs with your
explanation of the checkpoint boundary.
