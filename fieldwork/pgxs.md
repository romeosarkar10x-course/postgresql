# Upgrade a parcel counter

A warehouse has a manifest with two known counts and one missing count. Its dispatch view calls an extension function.
Can you add a packing report, keep the view working and later remove the library's SQL objects without losing data?

## Build and run

Use Linux amd64, GCC, GNU make, Bison, Flex, Perl, tar, bzip2 and Docker with both pinned images cached. Put
`postgresql-17.12.tar.bz2` and `postgresql-18.7.tar.bz2` from the [source inventory](../manual/SHA256SUMS) in one
directory. Run as an ordinary user from the repository root. Review local C and makefiles before building. The build
runs on the host. Use only trusted sources and a private checkout.

```sh
sh fieldwork/build-pgxs.sh /path/to/archives
./fieldwork/run.sh pgxs 17.12
./fieldwork/run.sh pgxs 18.7
```

The [builder](build-source.sh) checks each archive, stages an 8 KiB debug server with assertions under
`.debug/RELEASE/opt/course` and leaves system installations alone. Move that release directory aside to rebuild it. The
[Makefile](pgxs/Makefile) uses each server's pg_config to select PGXS, compiler flags, headers and installation paths. A
shared library belongs to its server major. The [control file](pgxs/parcels.control) selects the library and default
version. All paths enter a disposable, network-free container read-only. The runner checks the server and assertions and
runs the staged pg_regress against the new cluster. It compares [SQL](pgxs/sql/parcels.sql) with
[expected output](pgxs/expected/parcels.out). Run `sh tests/pgxs.sh` after edits to rebuild the module and test both
pins. Supply the archive directory to that command for an uncached run.

## Trace the change

1. Follow the [1.0 script](pgxs/parcels--1.0.sql) into [C](pgxs/parcels.c). The shell type lets the input and output
   functions name the type before its four-byte, by-value representation is complete. Compare a literal with an explicit
   integer cast. Both reject negative counts. Predict SQLSTATE 22003 for one more than the largest int32 count through
   the addition operator. Why must the cast also check the sign?
2. Compare the three plan outputs around the [update](pgxs/parcels--1.0--1.1.sql). The same view now returns the column
   directly. The planner asks the support function to simplify the call. Adding a constant zero preserves the value,
   including NULL. Adding one must still check for overflow. Explain the upgraded total of 9 across three rows and the
   empty total of 0 using the strict transition function and initial state.
3. Find two permission failures (42501). Installing C requires a superuser here. Only the explicit EXECUTE grant lets
   the loader run the packing report. It runs with caller rights and binds the counts as parameters. Trace the SPI
   result into the caller's memory context through SPI_palloc before SPI_finish frees the source. Division by zero
   raises 22012 inside SPI. Each exception block rolls back its subtransaction, releasing the failed SPI connection and
   temporary allocations. Check that the same session can still pack 9 and 20 parcels into boxes of four.
4. Predict why RESTRICT fails with 2BP01. Verify the view still totals 9. Drop the view and convert the column through
   text before retrying. Check both the missing type and the retained sum. A fresh default install follows the update
   path too. Dropping the extension removes database objects. Installed files stay in the local stage.

For a second trial, change the nonzero plan probe to a NULL of type parcels. Predict the effect of strictness, run both
tests and explain the regression diff before restoring the probe. Keep both release logs, your plan comparison, the
errors and the removal check for review.
