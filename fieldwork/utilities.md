# Choose a PostgreSQL utility

A dispatcher needs a verified copy of a cargo list before retiring its database. A second operator needs backups and a
rehearsal for changing replicas. Work inside the [offline runner](operations.md#disposable-postgresql-17-terminal-labs).
Use the [psql exercise](operations.md#script-a-transfer-with-psql) for the remaining Part VI client.

## Prepare once

Cache [both Docker images](operations.md#two-server-terminal-labs). Neither ships the embedded SQL preprocessor. Place
the two unmodified source archives from the [manual inventory](../manual/README.md#structure) in one directory. On Linux
amd64 use a C compiler, GNU make, Bison, Flex, Perl, tar, bzip2 and GNU coreutils. The host-built executable needs a
glibc compatible with the Debian image. If its loader reports a missing symbol version, build on a Debian 13 amd64 host.
The [builder](build-ecpg.sh) checks both archive hashes before extracting into temporary storage. It installs only the
preprocessors under ignored `.ecpg/`. Rerun after changing a pin.

```sh
sh fieldwork/build-ecpg.sh /tmp/course-manual
```

## Predict and rehearse

Before viewing the guide, predict whether a role can be dropped while it owns a database, whether a list of roles can
restore a table, and whether a verified backup proves a clean shutdown. Which commands could retain WAL, change a
replica's role or remove data if you skipped cleanup or dry-run options?

```sh
./fieldwork/run.sh utilities 17.12 harbour
./fieldwork/run.sh utilities 18.7 harbour
```

The [script](utilities.sh) prints each successful command with `+` and requires exit zero. It marks intentional misuse
with `-` and checks a nonzero exit and a matching diagnostic. Read the command lines as examples inside that fixture
only. The fixed arguments select the release and brief. The lab mounts the matching preprocessor read-only, checks its
version and proves which data directory answers through its private socket. It keeps a verified base backup before
working on separate copies. Never substitute a real server, archive or data directory.

**Worked example.** The role `pilot` owns `harbour`. Its seven rows live in `cargo`. Attempting to remove the owner
fails because ownership is a dependency. A custom archive retains table data, while a roles-only script contains
cluster-wide definitions. The runner restores just the table into `postgres`, counts seven rows through another
connection, then drops the old database and its owner. A later insert adds one row before an incremental backup.
Reconstructing the backup needs both the full and incremental directories in order. Verification checks files and WAL
against a manifest. Read the control file separately to determine shutdown state.

## Command guide

Each row shows the operation in the runner, the expected result and the mistake to diagnose. Read the exact options,
paths and order in [utilities.sh](utilities.sh). Find each program's reference page in the matching
[17.12](../manual/17.12.tsv) or [18.7](../manual/18.7.tsv) inventory by title.

| Utility             | Successful operation                                                            | Rejected use                                 |
| ------------------- | ------------------------------------------------------------------------------- | -------------------------------------------- |
| pg_config           | Read the installed version and locate the binary directory                      | Misspell the directory option                |
| ecpg                | Translate embedded COMMIT into a C transaction call                             | Preprocess malformed SQL                     |
| postgres            | Print the configured socket directory without starting another server           | Request an unknown setting                   |
| pg_ctl              | Confirm that the server is running                                              | Check a missing directory                    |
| pg_isready          | Observe accepting connections                                                   | Probe a nonexistent socket directory, exit 2 |
| initdb              | Initialize a separate cluster with a C locale                                   | Reuse a nonempty directory                   |
| createuser          | Create a non-login owner                                                        | Repeat the role name                         |
| createdb            | Assign ownership when creating the database                                     | Repeat its name                              |
| dropuser            | Remove the owner after cleanup                                                  | Drop the owner too early                     |
| clusterdb           | Reorder cargo using its designated index                                        | Select an absent relation                    |
| reindexdb           | Rebuild the primary index                                                       | Name a missing index                         |
| vacuumdb            | Vacuum and refresh statistics                                                   | Combine FULL with analyze-only               |
| pg_amcheck          | Check cargo after installing amcheck                                            | Supply an unmatched table pattern            |
| pgbench             | Complete two count transactions                                                 | Request zero transactions                    |
| pg_dump             | Write a custom archive for one database                                         | Select a missing table                       |
| pg_dumpall          | Find the owner in a roles-only SQL script                                       | Also request tablespaces only                |
| pg_restore          | Restore and count the archived cargo rows                                       | Treat plain SQL as an archive                |
| dropdb              | Remove only the verified source database                                        | Repeat without an existence guard            |
| pg_receivewal       | Create a physical slot, then release it                                         | Reuse an existing slot name                  |
| pg_recvlogical      | Create a logical slot with pgoutput, then release it                            | Duplicate the slot                           |
| pg_basebackup       | Take full and incremental backups                                               | Target a populated directory                 |
| pg_verifybackup     | Validate the full and reconstructed backups                                     | Use an initialized cluster with no manifest  |
| pg_combinebackup    | Reconstruct a full copy from the chain                                          | Reuse the output directory                   |
| pg_waldump          | Decode one record from backed-up WAL                                            | Pass a malformed starting location           |
| pg_walsummary       | Parse a generated summary in quiet mode                                         | Name a missing summary                       |
| pg_archivecleanup   | Preview the obsolete synthetic filename and confirm it remains                  | Give an invalid retention boundary           |
| pg_createsubscriber | Rehearse conversion on a disposable standby in dry-run mode                     | Omit the publisher connection                |
| pg_controldata      | Confirm clean shutdown                                                          | Inspect a missing directory                  |
| pg_checksums        | Scan a stopped, explicitly checksummed cluster                                  | Omit a valid cluster path                    |
| pg_resetwal         | Print control values on a stopped twin with -n and verify the control file hash | Point the preview at a missing directory     |
| pg_rewind           | Dry-run against a twin of the same system                                       | Compare unrelated systems                    |
| pg_upgrade          | Check compatibility with an empty same-release cluster                          | Specify a missing old directory              |
| pg_test_timing      | Sample clock overhead for one second                                            | Request zero duration                        |
| pg_test_fsync       | Exercise sync methods on a new temporary file                                   | Set zero seconds per test                    |

Slots can retain WAL, so the runner checks that none remain. The conversion preview can start a temporary server. Keep
reset, rewind and archive cleanup in dry-run mode. The upgrade check makes no major-version transition. The timing
exercises run on temporary storage and give no estimate of production durability or throughput.

## Independent brief

Withhold the script and guide. A depot with 19 cargo records is retiring its database and the `porter` role. Write the
commands and expected diagnostics to recover the table, retire the originals, prove a changed physical backup can be
reconstructed and assess replica conversion without committing it. Explain how to distinguish a configuration failure
from an unreachable server. For the other utilities have a reviewer choose fresh mistakes and ask for the safest
corrective command before revealing the log.

After saving your answer, compare with `./fieldwork/run.sh utilities 17.12 depot` and repeat on 18.7. Record the
release, brief, predictions, commands, before and after observations, rejected diagnostics, explanation and cleanup.
Every run rebuilds the fixture and removes its container. [Integration tests](../tests/utilities.sh) compare both sets
of command names with the manuals on both briefs. A script replay supplies engineering evidence only.
