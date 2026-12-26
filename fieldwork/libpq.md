# Follow a ticket through libpq

Predict which inserts survive a division error in a pipeline. Can the client reuse a connection after cancellation?
Which large objects can you delete when a receipt moves to the archive?

Use Linux amd64 with GCC, static glibc, GNU ld and Make, Flex, Bison, Perl, tar and bzip2. Cache both pinned Docker
images and the [matching source archives](../manual/SHA256SUMS). From the repository root, build the trusted clients
once. The build verifies both archives and puts binaries in `.libpq`. Rebuild after editing the C or embedded SQL
sources. Static linking can warn about libc name services. This lab uses a private Unix socket and explicit database
user.

```sh
sh fieldwork/build-libpq.sh ARCHIVE_DIRECTORY
```

Submit a view named `garbage(blob)` returning one oid per unreferenced object in `pg_largeobject_metadata`. The only
references are `attachments(blob oid)` and `archive(blob oid)`. Either may contain NULL. The view runs first with
everything referenced, then after rows disappear, and again after cleanup. The harness compares the exact candidates
before unlinking. Use only trusted SQL in this disposable database.

```sh
cat > harbour-libpq.sql << 'SQL'
CREATE VIEW garbage AS
SELECT oid AS blob FROM pg_largeobject_metadata
EXCEPT SELECT blob FROM attachments
EXCEPT SELECT blob FROM archive;
SQL
./fieldwork/run.sh libpq 17.12 harbour harbour-libpq.sql
./fieldwork/run.sh libpq 18.7 harbour harbour-libpq.sql
```

## Read the trace

Compare the two logs with [client.c](libpq/client.c). F means frontend and B means backend. The
[startup observer](libpq/startup.c) checks short untyped writes and reconstructs the first server handshake from socket
reads. It prints only message names and authentication codes. The query trace uses PQtrace after login and stops before
the object work. It exposes SQL and bound values, so use synthetic data only.

1. StartupMessage requests protocol 3. The server requests SASL (10), continues (11), finishes (12) and accepts (0). The
   local rule requires SCRAM. BackendKeyData supplies cancellation credentials. Keep them private. ReadyForQuery closes
   startup.
2. PQexec waits for the simple Query. Find the DataRow for 42. Then compare two PQexecParams calls. Parse carries the
   SQL with `$1`. Bind supplies the ticket and format codes, Describe requests portal metadata and Execute runs it. Sync
   requests a return to ReadyForQuery. The first Bind defaults to text input and requests text output (0). The second
   uses binary (1) both ways. Harbour ticket 401 is `00 00 01 91` in network byte order. Its 257 units arrive as
   `00 00 01 01`. Check type OID 23 and four bytes before decoding an int4.
3. PQsendQuery returns before completion. Follow PQflush, poll, PQconsumeInput and PQisBusy. A second connection waits
   for PgSleep, then PQcancelBlocking dispatches CancelRequest on a separate socket. Confirm ErrorResponse 57014 on the
   original session. Dispatch alone cannot prove cancellation. Drain through the NULL result and repeat the lookup.
4. Find three extended queries before the first pipeline Sync and a fourth before the next Sync. The first insert
   reports success. Division by zero (22012) rolls it back in this implicit transaction. The server skips work up to
   Sync. libpq reports PGRES_PIPELINE_ABORTED for the skipped insert and PGRES_PIPELINE_SYNC at the boundary. Check the
   recovered lookup and zero effects. An explicit failed transaction would still need ROLLBACK.
5. Match CopyInResponse and CopyOutResponse to CopyData, CopyDone, CommandComplete and ReadyForQuery. API lines count
   bytes where 17 omits payloads. 18 can also show the incoming data on the wire. Verify rows 7 and 8 in a new session.
   Compare the [ECPG program](libpq/embedded.pgc) with the blocking lookup. The preprocessor translates SQL with
   declared C host variables into calls. SELECT INTO assigns the result and SQLCA exposes errors. Compare its 257 units
   with the manually decoded field. Which program gives direct control over polling and Sync?
6. Trace the 4096-byte lo_write loop through the short final block. Large-object descriptors live within a transaction.
   A later overwrite rolls back. The reader gets 42501 before SELECT is granted on the object, then lo_read verifies
   every byte including the original prefix. Deleting a referencing row leaves bytes allocated. Omitting archive risks
   deleting a live receipt. Try a NOT IN filter and explain how a NULL hides a real orphan. The lab has one writer and a
   known reference set. In a shared database coordinate reference changes and inventory all owners and references before
   cleanup.

## Independent replay

Close this guide. Recreate the view in `depot.sql` and run `./fieldwork/run.sh libpq 18.7 depot depot.sql` and then
17.12. Save predictions, commands, release, site, submitted SQL and logs. Annotate both bind formats, cancellation and
recovery boundaries, durable rows, the access failure and the object counts before and after cleanup. Explain which
references protected each survivor and compare the two client implementations. A reviewer should verify the message
order, decoded values, transaction outcomes and cleanup against the new trace. Each run removes its container and
temporary cluster. Record the printed container name and verify it is absent from `docker ps -a`. Rerun to reset.
[Automated checks](../tests/libpq.sh) accept an alternative solution and exercise four errors.
