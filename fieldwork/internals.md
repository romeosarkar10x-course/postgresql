# Follow integer equality from disk to the planner

Of 1,000 dispatches, 700 use lane 1, 200 use lane 2 and 100 have no assigned lane. Predict both equality estimates.
Which code chooses those fractions? Can a correctly sized backup of this table still fail verification?

Use the [debug build prerequisites](pgxs.md#build-and-run), Python 3.9+, GNU timeout, prlimit and GDB on Linux with
permission to trace your own child processes. Use a trusted private checkout as an ordinary user. Run from the
repository root.

```sh
sh fieldwork/build-pgxs.sh /path/to/archives
./fieldwork/run.sh internals 17.12
./fieldwork/run.sh internals 18.7
```

Run `sh tests/internals.sh` to repeat both checks. Supply the archive directory on the first build. The
[runner](internals.sh) runs the staged binaries on the host. It creates a temporary cluster with a Unix socket inside a
private directory and no TCP listener. It stops the server before launching a single-user backend under GDB and removes
the cluster on exit. Never point a single-user backend at a running cluster.

The runner allows 90 seconds plus 15 seconds for shutdown. Set `DRILL_TIMEOUT` to a whole number from 1 to 90 to shorten
the run. Each process gets up to 45 CPU seconds and 1 GiB of address space. Files including logs are limited to 64 MiB
each. Allow 512 MiB free in /tmp for the small cluster and two backup copies. The fixed workload uses 1,000 rows, a 16
MiB temporary file limit per backend and a 64 MiB WAL checkpoint target. The WAL target is a soft limit. The tests
interrupt a live cluster, force a timeout and check cleanup before two fresh runs on each release.

## Reconstruct the bootstrap row

Read these paths inside each matching PostgreSQL source archive. Compare them with the first lines of output.

1. Find CATALOG in `src/include/catalog/pg_operator.h`. The relation OID is 2617. The oprrest field is a regproc with an
   optional lookup in pg_proc. Find operator 96 in the neighboring pg_operator.dat and resolve its oprrest name in
   pg_proc.dat. Distinguish int4eq, which compares two values, from eqsel, which estimates a restriction.
2. Follow `src/backend/catalog/genbki.pl` to the generated share/postgresql/postgres.bki under the staged prefix. Read
   the create column order and the insert for 96. The two 23s identify integer operands. The final three references are
   the implementation, restriction estimator and join estimator. Which one is 101?
3. Follow bootstrap_template1 in `src/bin/initdb/initdb.c` into the bootstrap backend and
   `src/backend/bootstrap/bootparse.y`. Compare the generated records with the live query in postgres after initdb
   builds the template and copies it. Explain each field of `2617|96|int4eq|101|eqsel`.

## Read the stack from caller to callee

Compare pg_stats with EXPLAIN ANALYZE for each lane. The most common value frequencies already include the effect of
NULL rows. Multiplying by 900 would discount NULLs twice. Read the stack up from set_baserel_size_estimates through
restriction_selectivity and the function manager to eqsel, eqsel_internal and var_eq_const. Match functionId to oprrest
and oproid to the operator. The conditional breakpoint selects constant 1. GDB's finish prints a return value close to
0.7. Multiply by 1,000 and round to whole rows. Check the estimate and the actual count.

The build deletes its temporary sources. A missing selfuncs.c listing is expected. Match the printed line numbers in
`src/backend/utils/adt/selfuncs.c` from the archive. Find where a matching value selects a frequency. Repeat with lane 2
by changing the GDB condition, single-user query and expected return value together. Predict the floating-point result
before rerunning and restore the original probe afterward.

## Inspect the backup

Read the [decoder](manifest.py) alongside the verifier output. The version 2 manifest identifies this cluster by its
system identifier. Check the SHA-256 of the original bytes through the newline before the final checksum line.
Reformatting the JSON changes those bytes. Locate the heap by pg_relation_filepath. Compare its size and SHA-256 with
the file entry. On timeline 1, convert the two WAL positions from hexadecimal high and low halves and subtract the start
from the end. A positive span alone cannot establish that the WAL can be read.

The verifier checks the backup including WAL parsing. The decoder then flips one bit in a second copy. Save the two
digests and the verifier's filename alongside both plans and the debugger trace. Explain why a size check passes and why
even a successful verification still needs a separate [restore exercise](incremental.md).
