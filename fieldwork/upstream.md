# Review a pg_config patch

A packaging script uses `pg_config --bindir` to locate psql. A local edit sends it looking under lib. How would you show
that the installation is sound and the option lookup is wrong? This regression is synthetic. Both published releases
pass the control. Keep the report and patch local.

## Reproduce the review

Start with the [parcel counter build prerequisites](pgxs.md#build-and-run). Add Git, GNU timeout, prlimit, Perl
Test::More and prove, GNU gettext, the en_US.UTF-8 locale, xmllint, xsltproc and local XML catalogs for DocBook XML 4.5
and DocBook XSL. Run as an ordinary user in a trusted private checkout with 1 GiB free in /tmp.

```sh
sh fieldwork/build-pgxs.sh /path/to/archives
./fieldwork/run.sh upstream 17.12 /path/to/archives
./fieldwork/run.sh upstream 18.7 /path/to/archives
sh tests/upstream.sh /path/to/archives
```

The [runner](upstream.sh) needs both the matching debug installation and a checksum-verified source archive. It builds
pg_config on the host under a private temporary prefix. Its separate debug server listens only on a private Unix socket.
It removes the server and workspace on exit. Each run allows 300 seconds plus 20 for cleanup. Shorten this with
DRILL_TIMEOUT in whole seconds. Each process gets 120 CPU seconds, 2 GiB of address space and 128 MiB per file. The
[repeat check](../tests/upstream.sh) includes damaged input and timeout cleanup.

In a full clone of the [PostgreSQL repository](https://git.postgresql.org/git/postgresql.git), compare
`git show REL_17_12:src/bin/pg_config/pg_config.c` with the same path at REL_18_7. Use `git log -p -- src/bin/pg_config`
to review history before proposing a change. The offline lab initializes Git inside each release snapshot and indexes
only the files under review. Follow git grep into info_items. Compare its switch mapping with show_item and the
no-argument loop. Predict which output will survive a changed mapping.

## Draft the report before reading the fix

> **pg_config --bindir returns the library directory in the modified build.** Linux x86-64, GCC, PostgreSQL 17.12 and
> 18.7, C locale, separate bin and lib under the configure prefix. In each modified installation run `pg_config`,
> `pg_config --bindir` and `pg_config --libdir` from the same bin directory. Expect the second command to print the
> BINDIR line's value. It exits successfully with the LIBDIR value instead. The no-argument listing is correct and both
> pristine builds pass. No running database is required.

Save the exact paths, compiler version and output for each build. In the printed patch, inspect the one-line C change.
Keep the neighboring initializer's indentation, braces and comma. Explain why modifying the shared path calculation
would risk breaking other callers. Check the new test and reference page together with the code. The lab stages the
fault as the review base, includes the new test with git add -N, checks whitespace, restores the base and applies the
printed diff with git apply after a dry run.

**Reviewer** — A path ending in /bin is a layout assumption. What about a relocated package or a Windows build?

**Response** — I replaced the suffix check with an exact comparison against the same executable's BINDIR entry,
including a status check for each command. Assertion four fails on the injected mapping and passes after replay. The
fixture needs distinct bin and lib directories to expose the fault. The reference page now names BINDIR and links to
psql. I tested Linux on both pins. Windows path separators, executable suffixes and line endings still need a native
run.

## Verify the evidence

- Read the Test Anything Protocol (TAP) plan and all four results from prove. Compare with the supplied
  `src/bin/pg_config/t/001_pg_config.pl`. This additional Test::More case runs independently of the full PostgreSQL Perl
  harness. A full submission should also run the project's suites with TAP enabled and register the new file in the
  Meson test list.
- Follow the marked Options string through `src/bin/pg_config/po/de.po`, msgfmt and the installed pg_config catalog.
  Native language support is enabled with `--enable-nls=de`. LANGUAGE selects German under a non-C message locale. Find
  Optionen in the help output. Keep the option spelling and configuration keys stable across translations.
- Read the new xref in `doc/src/sgml/ref/pg_config-ref.sgml`. Make validates the DocBook inputs and builds postgres.html
  with network access disabled for XML resolution. Check the rendered APP-PSQL target. Follow WAL in Acronyms to
  Write-Ahead Log and compare the glossary's log with a WAL record. The log is a sequence of records. One record
  describes a particular change or event.
- Compare redirected psql diagnostics for a missing socket with PG_COLOR set to always and never. Only the former should
  contain an escape byte. Auto mode depends on the terminal. Avoid comparing translated OS error text.
- Use the matching debug installation's pg_regress and pg_isolation_regress against the disposable server. Compare
  `src/test/regress/sql/boolean.sql` with its expected output. Trace `src/test/isolation/specs/deadlock-simple.spec`
  before opening the expected result. Both sessions hold ACCESS SHARE. The first upgrade waits, the second closes the
  cycle and receives a deadlock error, and the first completes. An expected error can be a passing test. Investigate any
  regression.diffs against locale and platform differences before changing expected output.

Keep the report, diff, review response and both runs together. For a fresh attempt, swap the docdir and htmldir mapping
on an installation where they differ. Write a failing assertion and justify which listing serves as the control.
