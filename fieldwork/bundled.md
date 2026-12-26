# Bundled modules and programs

A stall wants three changes. Record who edited a sale, send a key to a listener and recover space from abandoned
photographs. Decide which changes need a database object, a server restart or a separate program. Check the
[17](https://www.postgresql.org/docs/17/contrib.html) or [18](https://www.postgresql.org/docs/18/contrib.html) manual
for each name. Trace the calls in the [runner](bundled.sh) before checking your predictions.

After [caching both images](operations.md#two-server-terminal-labs), run from the repository root.

```sh
./fieldwork/run.sh bundled 17.12
./fieldwork/run.sh bundled 18.7
sh tests/bundled.sh
```

The last command reruns both and compares every `verified` name with the pinned F and G headings. Expect 51 modules on
17.12 and 53 on 18.7, counting the four examples under `spi` individually, plus two programs each. The runner uses a
fresh offline cluster, a private socket and synthetic data. Never run the inner script against a real database. In
particular, heap surgery bypasses normal visibility rules, and `vacuumlo` can delete data.

## Run the database exercises

For each name below predict the result, locate its SQL in the runner and repeat with a changed input and expected answer
in a working copy. Follow the same sequence as the `extension` helper.

1. Try `CREATE EXTENSION` as clerk, a login without database CREATE. Expect insufficient privilege (42501). Even trusted
   extensions need that privilege. For an untrusted extension, plan an administrator install. Check `superuser`,
   `trusted` and `requires` in `pg_available_extension_versions` before granting anything.
2. Install as the fixture administrator. Repeat the installation and identify duplicate object (42710). Explain why
   suppressing that error would leave the version unverified.
3. Run the named check in a transaction, then roll back to release its dependencies. For the notification exercise
   commit first and remove the trigger explicitly. Run `DROP EXTENSION ... RESTRICT`, then confirm absence from
   `pg_extension`. If removal fails, identify consumers before considering a cascading drop. Keep the cluster preload
   for statement statistics until the restart below.

| Modules                                               | Result to verify                                                                                                                                      |
| ----------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| `amcheck`, `pageinspect`                              | Validate the sales primary index and read the 8192-byte heap page header.                                                                             |
| `bloom`, `btree_gin`, `btree_gist`                    | Build three valid indexes on the same integer id and compare their access methods.                                                                    |
| `citext`, `unaccent`, `fuzzystrmatch`, `pg_trgm`      | Compare mixed case, normalize café, count one edit and score identical words.                                                                         |
| `cube`, `earthdistance`, `seg`                        | Measure a 3-4-5 distance, estimate one equatorial degree in metres and check interval containment. Install cube first for the geographic calculation. |
| `dblink`, `postgres_fdw`, `file_fdw`                  | Retrieve 42 over a second socket session, a mapped foreign table and a local data file.                                                               |
| `dict_int`, `dict_xsyn`                               | Keep six leading digits and expand supernova to include sn using the supplied rules.                                                                  |
| `hstore`, `ltree`, `xml2`                             | Extract a SKU, check ancestry and select an XML element.                                                                                              |
| `intagg`, `intarray`, `tablefunc`                     | Aggregate ids, sort a pair and pivot a quantity into a column.                                                                                        |
| `isn`, `uuid-ossp`, `pgcrypto`                        | Compare two ISBN forms, generate distinct UUIDs and compare digests after changing a product.                                                         |
| `lo`, `sslinfo`                                       | Delete a photo reference and verify its large object disappears. Confirm the local socket has no TLS.                                                 |
| `pg_buffercache`, `pg_freespacemap`, `pg_prewarm`     | Locate sales buffers, inspect recorded free space and preload one block.                                                                              |
| `pgrowlocks`, `pgstattuple`, `pg_visibility`          | Count a locked row, a live tuple and a visibility map entry.                                                                                          |
| `pg_surgery`, `pg_walinspect`                         | Force-kill a tuple only in a disposable copy. Find a Heap WAL record for a separate update.                                                           |
| `refint`, `autoinc`, `insert_username`, `moddatetime` | Check a receipt key after insert, generate a sequence value, stamp the editor and update the timestamp.                                               |
| `tcn`                                                 | Listen for the committed sales insert with id 43. Check the operation and key in the payload.                                                         |
| `tsm_system_rows`, `tsm_system_time`                  | Sample the single row by count and by a generous time budget.                                                                                         |
| `pg_stat_statements`                                  | Find the earlier context query after loading the shared library.                                                                                      |
| `pg_logicalinspect` (18 only)                         | Read version metadata from a serialized snapshot while the decoding slot exists.                                                                      |

## Exercise the other modules

For each session library, try loading as clerk and identify the permission denial. Load as administrator, inspect the
output and reconnect without loading. For each cluster library, try the persistent setting as clerk, apply it through
the fixture configuration, then restore the original file and restart. Verify the preload and archive settings are empty
and archiving is off. Record the failure and recovery signal for each exercise.

| Module                     | Check                                                                                                                                                                                                                                 |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `auto_explain`             | SHOW fails before loading. Set a zero threshold, find the marked query in the log and check the setting disappears on disconnect.                                                                                                     |
| `pg_overexplain` (18 only) | Read the plan node ID with EXPLAIN (DEBUG). Repeat after disconnect to see the option rejected.                                                                                                                                       |
| `auth_delay`               | Time a failed SCRAM login against a 400 ms delay with a 20 ms tolerance. Restore the original authentication rules.                                                                                                                   |
| `passwordcheck`            | Reject a one-character password, accept a stronger sample and repeat the weak assignment after removing the hook.                                                                                                                     |
| `basebackup_to_shell`      | Reject extra target detail for a fixed command, then stream a nonempty base.tar. This checks delivery only.                                                                                                                           |
| `basic_archive`            | Move the destination away, switch WAL and identify the failed segment. Restore the directory and compare the retry byte for byte.                                                                                                     |
| `sepgsql`                  | Reject session loading, preload and call sepgsql_getcon. A NULL context and rejected label identify disabled SELinux in this container. Drop the probe function. Enforcement requires a separate SELinux host with policy and labels. |
| `test_decoding`            | Deny slot creation to clerk. With logical WAL enabled, create a slot as administrator, decode sale 44, drop the slot and verify further reads fail.                                                                                   |

## Check Appendix G

Both [17](https://www.postgresql.org/docs/17/contrib-prog.html) and
[18](https://www.postgresql.org/docs/18/contrib-prog.html) list two client programs and no server applications. Install
a private link to each packaged binary, check its version, deny clerk CONNECT and try an absent database separately. As
administrator, map the sales filenode back to its table with `oid2name`. Preview orphan cleanup with `vacuumlo -n`,
verify the object remains, run cleanup and verify it disappears. Remove each link and check its absence. The image stays
unchanged. Explain when the row trigger in lo can prevent accumulation in the first place.

## Classify external extensions separately

Appendix H also separates third-party drivers, administration tools and procedural languages from core. For the
[optional spatial and vector workloads](spatial.md), check the project's server range and the distribution's build for
the exact major, architecture and operating system. These examples document major-version compatibility only. No
external package runs in this lab.

| External project | PostgreSQL 17 | PostgreSQL 18 | Evidence                                                                                                                             |
| ---------------- | ------------- | ------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| PostGIS 3.6.2    | Supported     | Supported     | [Build requirements](https://postgis.net/stuff/postgis-3.6.2-en.pdf#page=34) cover 12–18. Check GEOS and PROJ too.                   |
| pgvector 0.8.2   | Supported     | Supported     | [Release history](https://github.com/pgvector/pgvector/blob/v0.8.2/CHANGELOG.md) records 18 support in 0.8.1 and an 18 fix in 0.8.2. |
| pg_cron 1.6.8    | 17 build      | 18 build      | [PGDG packages](https://apt.postgresql.org/pub/repos/apt/pool/main/p/pg-cron/) separate postgresql-17-cron and postgresql-18-cron.   |

For review, submit the release, prerequisites, denied identity, observed result, exact failure, corrective action and
removal evidence for each item. Repeat one changed probe per group without the guide. Explain why a package for the
wrong server major, a disabled policy and a missing database privilege need different remedies.
