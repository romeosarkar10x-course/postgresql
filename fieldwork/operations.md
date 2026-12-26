# Operations notebook

Use Docker and the repository root. The single-host drills use local sockets and disposable clusters. Multi-container
drills use private Docker networks. Containers remove their clusters on exit, including after a failed assertion. Keep
terminal output outside the container. Predict the outcome in Notes before each run. A script exit of zero verifies its
assertions. Review explanations separately.

## Disposable PostgreSQL 17 terminal labs

Cache the [Linux amd64 image](../manual/postgres-image.sh) once with
`docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh 17.12)"`. Then run a drill offline from the
repository root, for example `./fieldwork/run.sh rescue`. A missing digest fails the run. The same [runner](single.sh)
handles `availability`, `backfill`, `benchmark`, `connections`, `contention`, `corruption`, `monitoring`, `operations`,
`programs`, `recovery`, `rollout` and [project submissions](projects/README.md). Use
`TARGET=late_boat ./fieldwork/run.sh recovery` for the second recovery point. The Compose commands below remain
available for benchmark and recovery with the same image and resource limits.

By default each run gets two CPUs, 1280 MiB RAM including a 1 GiB temporary workspace, 32 MiB shared memory, 96
processes and 90 seconds. The runner accepts `DRILL_TIMEOUT` from 1 to 90 seconds, with three seconds for forced
termination. PostgreSQL runs as an unprivileged OS user on a read-only root with no external network. Only required
scripts and synthetic fixtures or a snapshot of your submission (under 128 KiB) are mounted read-only. Keep credentials
and real data out of submissions. Local connections use a private socket. Availability and authentication also use
loopback with newly generated certificates and passwords.

The [cluster setup](cluster.sh) checks for temporary storage, read-only root and loopback isolation before
initialization. It verifies the connected server's data directory against the new cluster before the exercise starts.
Recovery verifies a base backup before the crash. Corruption retains the verified original while damaging a copy and
withholding a WAL segment. Rerun the command to rebuild the synthetic baseline. Use `sh tests/single.sh` with Node and
Docker Compose to check runtime configuration, interruption, timeout, removal and a clean repeat. The
[offline limits](offline.sh) also apply to each backup stage and to the mixed-version comparison. After caching both
images below, run `sh tests/staged.sh` to check interruption, timeout, cleanup and two row counts for each of those
commands.

## Install PostgreSQL packages

Predict which files can exist after a failed installation. Would a working `psql --version` prove a local server is
installed? Record your prediction, the package versions and the commands in your notes. Read Chapter 16 for
[17](https://www.postgresql.org/docs/17/install-binaries.html) or
[18](https://www.postgresql.org/docs/18/install-binaries.html).

Cache both Linux amd64 images and four Debian 13 PGDG archives from the repository root. Keep the directory for retests.
The [SHA-256 pins](packages.sha256) match the trixie-pgdg amd64 package index at capture. If a version leaves the pool,
use a cached copy matching the same hash. Never substitute the newest package by name.

```sh
packages=$(mktemp -d)
for release in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$release")" || break
done
while read -r hash file; do
    version=${file#*_}
    curl -fSsL "https://apt.postgresql.org/pub/repos/apt/pool/main/p/postgresql-${version%%.*}/$file" \
        -o "$packages/$file" || break
done < fieldwork/packages.sha256
(cd "$packages" && sha256sum -c -) < fieldwork/packages.sha256
```

The [installer](packages.sh) runs offline. The runner snapshots only the requested archives, verifies both digests
before container creation and checks them again inside. For this drill, container root has only the capabilities to
enter a chroot and switch users. It copies the pinned Debian runtime and package database into an additional 700 MiB
executable tmpfs under the same 1280 MiB memory limit. All package changes happen in that copy. Existing dependencies
stay installed. The exercise covers local `dpkg` installation and verification. It skips APT repository configuration
and service management. The image policy denies service start and stop requests.

1. Run `./fieldwork/run.sh packages 17.12 together "$packages"`. Look for the absence of both staged binaries after
   removal. One `dpkg -i` transaction then unpacks both archives and orders configuration by dependency. Compare
   `install ok installed 17.12-1.pgdg13+1 amd64` for both packages with the shorter upstream version.
2. Check the final executable path. After `dpkg --verify`, the runner switches to the postgres OS user, starts the
   staged tools and compares the live postmaster's `/proc` executable and SQL server version before and after restart. A
   row with receipt ID 42 must survive. The original image also contains PostgreSQL, so a version check alone could
   accept the wrong binary.
3. Run `./fieldwork/run.sh packages 17.12 server-first "$packages"`. Match the dependency error to
   `install ok unpacked`. The server files exist but configuration failed because the client was absent. Installing the
   client, then running `dpkg --configure postgresql-17` inside the copy completes the repair. Keep the diagnostic and
   the two final package states. The drill succeeds only after checking the failure and the recovery.

**Changed practice.** On 18.7, choose between `client-first`, `together` and `server-first` to demonstrate a working
client installation before any server files appear. Predict the effect of the separate JIT package on removal. Explain
which lines establish the exact Debian revision, which establish a live server and which prove persistence. Save the
container name and verify it is absent with `docker ps -a` after exit. Rerunning starts from the pinned image. Run
`sh tests/packages.sh "$packages"` for all three orders, checksum refusal, timeout, cleanup and a clean repeat on each
release. Delete the four cached archives when finished.

## Build PostgreSQL from source

A depot needs a server with 8 KiB pages. Prove that the new process runs your build, even though the runtime image
already contains PostgreSQL. Predict the executable path, release suffix, `block_size` in bytes and the two totals after
restart. Refer to the Make instructions for [17](https://www.postgresql.org/docs/17/install-make.html) and
[18](https://www.postgresql.org/docs/18/install-make.html).

Use an unprivileged Linux amd64 build account with GCC, GNU Make, Bison, Flex, Perl, GNU coreutils, tar, bzip2, an
executable `/tmp` with at least 2 GiB free and a local Docker daemon. Use a glibc toolchain compatible with the Debian
runtime. Download the two `.tar.bz2` files from the [archive links](../manual/README.md#structure) into
`/tmp/course-manual`. Cache both [runtime images](#two-server-terminal-labs). Start in the repository root. Only run
trusted builds. The smoke test executes programs and loads libraries from the supplied stage.

```sh
stages=$(mktemp -d)
for release in 17.12 18.7; do
    sh fieldwork/build-source.sh /tmp/course-manual "$release" 8 "$stages/$release" \
        && ./fieldwork/run.sh source-build "$release" 8 "$stages/$release" || break
done
```

Read the [builder](build-source.sh) alongside the output. It snapshots the selected archive and verifies the
[course checksum](../manual/SHA256SUMS) before extraction. On failure replace the archive from the release directory and
verify again. Keep the trusted checksum unchanged. The host runs these steps, outside the server time limit.

1. `./configure` probes the toolchain and writes Makefiles. The lab disables ICU, readline and zlib to reduce
   dependencies, and uses `-O0` for quick compilation. This build lacks ICU collations, readline editing and gzip
   support. Use a separate optimized build for performance comparisons.
2. `make -j6` compiles the server and clients. `--prefix=/opt/course` describes their runtime location.
   `make install DESTDIR=...` prepends a private staging directory to installation paths. The builder moves that tree
   into a fresh destination and checks `opt/course/bin/postgres --version`. A pre-existing destination stops the build.
   No privileged installation is needed.
3. The [runner](single.sh) mounts only the installation subtree at `/opt/course` read-only alongside the lab scripts.
   The [smoke test](source-build.sh) selects the staged binaries via `PATH` and libraries via `LD_LIBRARY_PATH`. Inspect
   `pg_config --configure` for build options and `ldd` for the resolved `libpq.so.5` under `/opt/course/lib`. If the
   loader reports a missing GLIBC version, compare the build and runtime toolchains. The builder links against the
   image's math library to avoid newer host math symbols. Other ABI differences can still require rebuilding on a
   matching Debian host.
4. Compare the six tool versions with the live SQL settings. Expect `Running 17.12-course|8192` or
   `Running 18.7-course|8192`. The suffix distinguishes this server from the packaged copy. Two loads of 11 and 13 units
   must survive a fast restart. After a clean stop, compare the control file's block size with SQL. The offline
   container and its private cluster disappear on exit. Keep the stage for the next step.

### Diagnose a mismatched build

Run `./fieldwork/run.sh source-build 17.12 16 "$stages/17.12"`. Explain why startup succeeds but the check exits with
status 1. The second argument describes the expected page size. PostgreSQL fixes it at compile time and writes it into
the cluster at initialization. A reload cannot change it.

For a fresh attempt, deliver a 16 KiB build for each release in a new stage. Choose the configure option yourself before
consulting the helper. Predict the byte count and repeat the checks. Explain why an existing 8 KiB data directory would
need a logical migration. Save the checksums, build options, loader result, failure diagnostic, running settings and
restart totals. Remove only your own staging tree with `rm -rf -- "${stages:?}"` when done. The
[integration suite](../tests/source-build.sh) runs with `sh tests/source-build.sh /tmp/course-manual`. It builds four
times and checks wrong pins, corrupt input, both profiles, container removal and a clean repeat. It records no
independent learner evidence.

## Initialize a cluster

Cache both [pinned images](#two-server-terminal-labs). Run from the repository root. The runner accepts
`./fieldwork/run.sh initialize RELEASE LOCALE ENCODING CHECKSUMS FILE`. Each invocation builds a new offline cluster.
Your file runs as the cluster administrator in psql. Use only your own trusted scripts and synthetic data.

**Predict first.** Which database will contain cargo after loading the clone? What survives a clean restart? Predict
whether a UTF8 template can produce a LATIN1 database and whether omitting the checksum flag gives the same result on
17.12 and 18.7.

**Worked example.** A harbour receives `1,café` and `2,茶`. Use a UTF8 cluster with libc locale `C.utf8` and page
checksums enabled. The [runner](initialize.sh) creates database `manifest` with an empty
`cargo(id int primary key, item text not null)` and a per-run marker. psql starts in `postgres`. Copy the template from
there, switch into the new database, then have the client read the UTF8 CSV in the container.

```sh
cat > harbour.sql << 'SQL'
CREATE DATABASE harbour TEMPLATE manifest;
\connect harbour
\copy cargo FROM '/tmp/cargo.csv' WITH CSV
SQL
./fieldwork/run.sh initialize 17.12 C.utf8 UTF8 on harbour.sql
./fieldwork/run.sh initialize 18.7 C.utf8 UTF8 on harbour.sql
```

Read the printed `initdb` options. Locale sets the default sort and character classification rules. Encoding determines
which characters the server can store. Checksums help detect damaged pages on read. PostgreSQL 17 defaults to off, 18 to
on. The runner requests `--data-checksums` for on and uses `--no-data-checksums` for off on 18. Compare the live
database locale, encoding and `data_checksums` to the requested values.

**Diagnose the error.** Before your file runs, the runner attempts to clone `manifest` with the other encoding and
locale `C`. Expect SQLSTATE `22023`, psql exit 1 and no `bad_copy`. An ordinary template may already contain text or
indexes that depend on those settings. Use `template0` for a pristine database with different settings. Try substituting
`template0` for `manifest` in a copy of the example. Explain why the load fails even though database creation succeeds.

A successful run shows only the clone receiving rows. The runner checks both copies of the marker and the exact cargo,
then uses `pg_ctl -m fast -w stop`. Fast shutdown aborts open transactions and completes a clean shutdown.
`pg_controldata` must report `shut down` before the runner starts the same data directory again. It reconnects, checks
settings and rows, and verifies a second clean shutdown. Rerunning the command resets everything except your host file.

**Independent practice.** Start a new file without the example. The depot requires the plain C locale, ISO-8859-1 server
encoding and checksums disabled. Use the same template to create `depot`. Load the entire UTF8 file at `/tmp/cargo.csv`,
leaving the original empty. Its contents are

```csv
item,id
crème,8
café,3
piñata,5
```

Submit on both releases. Save your prediction, release, brief, commands, script, exit status, before and after output
and cleanup evidence. Check that `docker ps -a --filter name=NAME` has no row for the printed container name. Explain
why these accents survived and whether the harbour's second item would. Compare the server byte count for `café` across
the two briefs. The [integration tests](../tests/initialize.sh) exercise both briefs. A scripted result alone gives no
independent credit.

## Trace settings across a restart

Cache [both images](#two-server-terminal-labs). Run `./fieldwork/run.sh settings RELEASE BRIEF FILE` with your own
trusted psql file. Each run uses a new private cluster. The [runner](settings.sh) reads your file three times. Use
psql's boolean variables to select the phase. When `apply` is true you administer the cluster from `postgres`. When
`session` is true you connect as `clerk` to the named database. When both are false you return as administrator to undo
your changes. Let the runner manage files, reloads, restarts and connections.

**Predict first.** Write the winning value and source of `work_mem` for each login below, after a session change and
after RESET. Which change needs a restart? If an included file contains an invalid value, what will a fresh client see?

**Worked example.** Harbour wants 8 MB for the cluster and 110 connection slots. Its database requests 10 MB and the
clerk requests 12 MB. Run one session with 14 MB. The server will also start once with `-c work_mem=7MB`.

```sh
cat > harbour-settings.sql << 'SQL'
\if :apply
ALTER SYSTEM SET work_mem = '8MB';
ALTER SYSTEM SET max_connections = 110;
ALTER DATABASE harbour SET work_mem = '10MB';
ALTER ROLE clerk SET work_mem = '12MB';
\elif :session
SET work_mem = '14MB';
\else
ALTER ROLE clerk RESET work_mem;
ALTER DATABASE harbour RESET work_mem;
ALTER SYSTEM RESET work_mem;
ALTER SYSTEM RESET max_connections;
\endif
SQL
./fieldwork/run.sh settings 17.12 harbour harbour-settings.sql
./fieldwork/run.sh settings 18.7 harbour harbour-settings.sql
```

Read the trace as `login@database setting|source|sourcefile`. PostgreSQL reports `work_mem` in kB. The runner adds
`include = 'dispatch.conf'` to `postgresql.conf`. The included 5 MB replaces the initial 4 MB. It then writes `bad_unit`
instead. Compare the file inspection with the live setting using these queries in the [runner](settings.sh).

```sql
SELECT
    sourcefile,
    sourceline,
    name,
    setting,
    error
FROM
    pg_file_settings
WHERE
    error IS NOT NULL;

SELECT
    name,
    setting,
    unit,
    source,
    sourcefile,
    context,
    pending_restart
FROM
    pg_settings
WHERE
    name IN ('work_mem', 'max_connections');
```

The file view identifies the bad line even before reload. A successful reload request means the signal was sent. The log
records the rejected value and a new connection still sees 5120. The runner repairs the file before proceeding. ALTER
SYSTEM writes `postgresql.auto.conf`, read after the main file. On reload, the new 8192 takes effect while
`max_connections` shows `100|postmaster|t`. Restart changes that to `110|postmaster|f`.

| Login during the command-line override | Expected kB | Source       |
| -------------------------------------- | ----------: | ------------ |
| postgres@postgres                      |        7168 | command line |
| postgres@harbour                       |       10240 | database     |
| clerk@postgres                         |       12288 | user         |
| clerk@harbour                          |       12288 | user         |

Login defaults apply on connection. SET takes the clerk to 14336 and RESET returns to 12288. Restart without the
command-line override exposes the 8192 cluster setting again. Your cleanup must remove the persisted defaults. The
runner removes its include, restarts and checks both the original slots and memory settings.

**Independent practice.** Close the example and write a new file for brief `depot`. Require 120 connection slots, 6 MB
cluster-wide, 9 MB for the depot database, 15 MB for the clerk elsewhere and 18 MB for the clerk in depot. Give only the
test session 20 MB. Restore the baseline. Run both releases. Save your predictions, brief, script, commands, release,
exit status, trace and the empty result of `docker ps -aq --filter name=NAME` for the printed container name. Explain
the rejected edit and each change of source. Rerun to reset. The [integration checks](../tests/settings.sh) provide
scripted evidence only.

## Authenticate local clients

Cache [both images](#two-server-terminal-labs). Supply a text file with ordered `pg_hba.conf` records, a line containing
exactly `# ident`, then `pg_ident.conf` mappings. The [runner](authentication.sh) keeps an administrative peer rule for
`postgres` on database `postgres`. It creates a private socket, binds only to container loopback and generates one-day
certificates and a random SCRAM password in temporary storage. Keep real credentials out of this file.

For `harbour`, allow the OS user `postgres` to become `checker` through the socket. Make `stranger` attempt the same
peer check and fail. Over TLS on 127.0.0.1, require SCRAM for `clerk` and a trusted certificate with a matching common
name for `courier`. Explicitly reject all other connections. Predict the first matching record for each client, a
plaintext clerk, a wrong password and a courier presenting a trusted stranger certificate. Which errors should change
when the password expires or the certificate authority changes?

```sh
cat > harbour-auth.conf << 'CONF'
local harbour checker,stranger peer map=staff
local all all reject
hostssl harbour clerk 127.0.0.1/32 scram-sha-256
hostssl harbour courier 127.0.0.1/32 cert
host all all 127.0.0.1/32 reject
# ident
staff postgres checker
CONF
./fieldwork/run.sh authentication 17.12 harbour harbour-auth.conf
./fieldwork/run.sh authentication 18.7 harbour harbour-auth.conf
```

Read each success as role, server address, TLS flag and client distinguished name from `pg_stat_ssl`. Peer gets the OS
identity from the kernel. The map permits only one requested role. A failed match ends authentication. Move the final
`host` rule above the TLS records and observe how even a correct password loses access. The runner inspects
`pg_hba_file_rules` and `pg_ident_file_mappings` before activation and restricts grants to the named roles, database,
methods and loopback address. The first matching record governs each new connection.

The client uses `verify-full` to check the server chain and IP address. The server checks the client certificate on the
`cert` path. Compare a wrong password with the same correct password before and after `VALID UNTIL` moves into the past.
Both failures look alike to the client. The runner confirms expiry in the server log and restores validity. It then
replaces the authority and both endpoint key pairs, reloads the server and opens fresh connections. Compare the two
server fingerprints. Explain why old client trust fails first, why the old client key and certificate still fail after
updating trust, and why a newly issued pair succeeds.

Close the example. Write `depot-auth.conf` for database `depot`. Keep the same socket policy and explicit denials.
Require a certificate for `clerk` and SCRAM for `courier`. Run
`./fieldwork/run.sh authentication RELEASE depot depot-auth.conf` on 17.12 and 18.7 before reading the
[tests](../tests/authentication.sh). Save the brief, predictions, file, commands, diagnostics, fingerprints and
explanation. Each run removes its cluster and keys. Rerun to reset. Each successful policy also runs the
[provider failure exercise](providers.md). Read its prediction prompt before starting.

## Separate five roles

After [the isolation rehearsal](#security-old-snapshots-and-failover), design the grants yourself. Cache
[both images](#two-server-terminal-labs). Supply only a trusted administrator script. Each run creates five restricted
roles, a non-login schema owner `custodian` and four logins. The owner's `parcels(tenant name, qty int)` has one row
each for reader, writer and third. A public namesake and temporary tables can shadow it. Writer activity is logged,
initially including bound parameters. Use synthetic values only.

Predict which rows each session sees before and after the grants, whether deployer can create before switching roles,
and whether writer could impersonate reader with a default membership. Which log setting protects a failing statement?

```sh
cat > harbour-roles.sql << 'SQL'
GRANT custodian TO deployer WITH INHERIT FALSE, SET TRUE;
GRANT pg_monitor TO operator WITH INHERIT TRUE, SET FALSE;
GRANT reader TO writer WITH INHERIT TRUE, SET FALSE;
ALTER ROLE reader SET search_path = pg_catalog, harbour, pg_temp;
ALTER ROLE writer SET search_path = pg_catalog, harbour, pg_temp;
ALTER ROLE writer SET log_parameter_max_length = 0;
ALTER ROLE writer SET log_parameter_max_length_on_error = 0;

SET ROLE custodian;
GRANT USAGE ON SCHEMA harbour TO reader;
GRANT SELECT ON harbour.parcels TO reader;
GRANT INSERT ON harbour.parcels TO writer;
ALTER DEFAULT PRIVILEGES IN SCHEMA harbour GRANT SELECT ON TABLES TO reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA harbour GRANT INSERT ON TABLES TO writer;
ALTER TABLE harbour.parcels ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON harbour.parcels TO reader
    USING (tenant = current_user) WITH CHECK (tenant = current_user);
SQL
./fieldwork/run.sh roles 17.12 harbour harbour-roles.sql
./fieldwork/run.sh roles 18.7 harbour harbour-roles.sql
```

Expect reader to see 11, writer to see 22 and the owner to see all three rows. Writer inherits reader's access but
cannot switch identity. Deployer must switch explicitly to exercise ownership, including the usual owner bypass.
Operator inherits monitoring privileges without parcel access. Login settings are separate from inherited privileges.
Naming `pg_temp` last prevents implicit temporary relation lookup first. Default grants follow the creating role and
only affect new tables. Apply row policies separately before storing tenant data in those tables.

Try omitting the default SELECT grant. Existing reads still work but the next deployment loses access. Try dropping the
second logging override. The [runner](roles.sh) sends a random canary with psql `\bind` on success and on division by
zero. It requires both statements in the server log and rejects a leaked canary without printing it. These limits only
suppress bind values. SQL literals and error text can still leak secrets.

### Independent depot brief

Close the example. Write `depot-roles.sql` from scratch for the same five roles and data in schema `depot`. Give
deployer explicit owner switching only, operator inherited monitoring only and writer inherited reader access only. No
other memberships or delegation of role, schema, table or column privileges. Reader gets schema usage and SELECT. Writer
can also insert and update. Apply the same rights to future custodian tables in this schema alone. Keep parcels
tenant-private for reads and writes, including reassignment, with ordinary owner bypass. Resolve catalog, application
and temporary names in that order for both tenant logins. Retain writer statement and error logging while suppressing
bound values.

Run `./fieldwork/run.sh roles RELEASE depot depot-roles.sql` on 17.12 and 18.7 before reading the
[checks](../tests/roles.sh). Save predictions, release, brief, SQL, command, initial denial, final rows and log verdict.
Explain why a filtered update can silently affect zero rows while a forbidden new tenant raises 42501. Verify the
printed container name is absent from `docker ps -a`. Rerun for a fresh cluster. Your host SQL remains.

## Script a transfer with psql

Cache [both images](#two-server-terminal-labs). Run `./fieldwork/run.sh psql RELEASE BRIEF FILE` with a trusted psql
script. Each run creates a private cluster and discards it on exit. The [runner](psql.sh) starts a fresh
`psql -Xq -v VERBOSITY=verbose ... -f /answer.sql` per attempt. `-X` skips startup files, `-q` suppresses command tags
and `-f` reads the file with line numbers for diagnostics. Leave verbose errors enabled so the runner can check
SQLSTATE.

**Predict first.** In `Dock A(id int PRIMARY KEY, name text UNIQUE, balance int)`, O'Neil, Sam has 100, East has 10 and
Reserve has 7. East can hold at most 30. Predict the balances, stdout and client exit status after moving 25, then after
moving 4 from the original balances. What if each update commits separately?

The runner supplies `-v` variables. `:"book"` quotes one identifier, including embedded double quotes. `:'sender'`
quotes a SQL literal, doubling apostrophes. Raw `:sender` would splice text into SQL. Inside an existing SQL string
`':sender'` stays literal. Cast the quoted amount to an integer. The trusted boolean `:help_only` controls a client
branch. Use `\?` for psql commands and `\h UPDATE` for SQL syntax. Find the optional WHERE clause in that help before
writing the debit. Without a filter, even Reserve would change.

<!-- prettier-ignore -->
```sh
cat > harbour-psql.sql << 'SQL'
\set ON_ERROR_STOP on
\if :help_only
\h UPDATE
\else
BEGIN;
UPDATE :"book" SET balance = balance - :'amount'::int WHERE name = :'sender';
UPDATE :"book" SET balance = balance + :'amount'::int WHERE name = :'recipient';
COMMIT;
\pset format csv
SELECT name, balance FROM :"book" ORDER BY id;
\endif
SQL
./fieldwork/run.sh psql 17.12 harbour harbour-psql.sql
./fieldwork/run.sh psql 18.7 harbour harbour-psql.sql
```

The help call must print only the client's UPDATE help and leave all rows unchanged. The credit of 25 violates
`credit_limit` (23514). With `ON_ERROR_STOP`, psql exits 3 before the report. Disconnect rolls back the open
transaction. The runner treats this expected failure as a checkpoint. Remove BEGIN and COMMIT in a copy and retry. The
debit persists at 75 even though psql still exits 3. Restore the transaction and remove the stop setting instead. By
default psql continues past the error, the aborted transaction rolls back at COMMIT and the script can exit 0 with a
misleading report. On success expect exit 0 and exactly these CSV lines, including the header and final newline.

```text
name,balance
"O'Neil, Sam",96
East,14
Reserve,7
```

**Independent practice.** Close the example. Write a fresh `depot` script for the same variable contract. Help mode must
return only UPDATE help with status 0 and no changes. Otherwise debit the sender, then credit the recipient as one
transaction. On a rejected credit require exit 3, no stdout and no changes. After success return 0 and print all rows in
descending id order, balance then name separated by a single tilde, one newline per row, no header, padding, quotes
added by the client or footer. Names can contain punctuation but no tilde or newline.

Run both releases. A second fixture changes the identifier, keys, names and amount. A trigger records the transaction ID
of each committed update to catch split transfers. The runner compares stdout byte for byte and rereads all rows in a
separate session after each call. Save the release, brief, fixture, predictions, file, commands, before and after rows,
exit traces, explanation and empty `docker ps -aq --filter name=NAME` result for the printed container name. Rerun to
reset. [Integration tests](../tests/psql.sh) are scripted checks only.

## Exercise the other Part VI utilities

Use the [utility guide](utilities.md) to prepare the two preprocessors and run the 34 other client and server programs
on each release. Predict ownership failures and distinguish backup formats before running the examples.

## Two-server terminal labs

Use Docker Compose and GNU `timeout` on Linux. Cache the 17.12 image above. For `move`, `transfer`, `logical` and
`upgrade`, also run `docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh 18.7)"`. Then run
`./fieldwork/run.sh NAME` offline. These drills use a 17.12 source, 18.7 destination and 18.7 client. The `physical`
drill uses 17.12 throughout.

Each run gets a random Compose project, an internal network without published ports and a fresh password. The
[base configuration](move.yaml) caps each container at two CPUs, 1280 MiB RAM and 96 processes. Each server has 1 GiB of
temporary database storage. The client has a 256 MiB workspace and sees only a read-only copy of its scripts. Stopping a
server discards its cluster. Rerun the command to rebuild both clusters from synthetic data.

`DRILL_TIMEOUT` sets a 1 to 90 second deadline for startup and execution (default 90). Allow extra time for forced
termination and project cleanup. With Node available, run `sh tests/pair.sh` to inspect the live configuration, test
interruption and timeout, and verify cleanup after two runs of every drill with different fixture sizes.

## Practice before the rehearsals

Filter **Operations** by **result** and search for these IDs. Each report grades SQL against visible and hidden incident
data. Save the report, then test the same decision in its live rehearsal.

| Rehearsal    | Report ID             | Decision                                           |
| ------------ | --------------------- | -------------------------------------------------- |
| Backups      | `recovery-objectives` | Which drills exceeded the loss or downtime budget? |
| Corruption   | `wal-continuity`      | Where does the readable archive stop?              |
| Migrations   | `rollout-parity`      | Which rows block cutover?                          |
| Connections  | `connection-reserve`  | How many connections can each replica use?         |
| Monitoring   | `alert-duration`      | How long did each incident last?                   |
| Availability | `promotion-ledger`    | Which requests have missing or duplicate effects?  |
| Upgrades     | `upgrade-canary`      | Which checks block promotion?                      |

## Browser labs

[Enable the local manager](../README.md#browser-migration-lab) and follow the
[browser rehearsal guide](../README.md#browser-rehearsals). Each link selects the same rehearsal as
`./fieldwork/run.sh NAME`. Download the report before each repeat.

| Practice                   | Browser lab and terminal name                                           |
| -------------------------- | ----------------------------------------------------------------------- |
| Backup and restore         | [`backups`](http://127.0.0.1:8000/#/migrate-shop?lab=backups)           |
| Deletion and corruption    | [`corruption`](http://127.0.0.1:8000/#/migrate-shop?lab=corruption)     |
| Application migration      | [`rollout`](http://127.0.0.1:8000/#/migrate-shop?lab=rollout)           |
| Connection overload        | [`connections`](http://127.0.0.1:8000/#/migrate-shop?lab=connections)   |
| Incident response          | [`monitoring`](http://127.0.0.1:8000/#/migrate-shop?lab=monitoring)     |
| Security and failover      | [`availability`](http://127.0.0.1:8000/#/migrate-shop?lab=availability) |
| Major upgrade and fallback | [`upgrade`](http://127.0.0.1:8000/#/migrate-shop?lab=upgrade)           |
| Same-version server move   | [`physical`](http://127.0.0.1:8000/#/migrate-shop?lab=physical)         |
| Cross-version server move  | [`logical`](http://127.0.0.1:8000/#/migrate-shop?lab=logical)           |
| Upgrade method comparison  | [`compare`](http://127.0.0.1:8000/#/migrate-shop?lab=compare)           |

For each run, save your prediction, commands, measured outcomes and cleanup status. Repeat independently on changed data
and explain any difference. Use the [advanced course roadmap](../TODO.md) to plan further practice.

## Throughput and storage

Run `docker compose --profile fieldwork run --rm benchmark`. Predict whether a partial B-tree helps both a selective
lookup and the whole report on each fixture. Compare output equality first. The script checks both outputs before
showing the indexed measurements. Record estimated and actual rows, loops, shared hits and reads, temporary blocks (zero
if omitted), index bytes, and WAL bytes for 50 rolled-back changes. Count work per loop. Explain why a scan can be
rational on a small table. Re-run with a covering candidate in a copy, preserving both output checks. Report variation
and maintenance cost before recommending it. No timing or plan shape earns credit by itself.

The [storage lab](storage.md) maps two main segments and three auxiliary forks, then tracks TOAST chunks through an
update and vacuum. Only this drill raises the memory limit to 1792 MiB and adds a dedicated 1088 MiB temporary
tablespace mount to cross the 1 GiB segment boundary.

In the [heap lab](heap.md), match raw line pointers and tuple headers to two readers. Track visibility map bits and
index-only heap fetches through pruning and freezing.

In the [B-tree lab](btree.md), follow leaf splits at two fillfactors. Compare duplicate keys with deduplication on and
off, expand posting lists and check the trees with amcheck.

In the [stock lab](wal.md), evict a clean buffer, compare first and subsequent WAL images and check which rows survive a
controlled server crash.

In the [load lab](load.md), find saturation for three pgbench scripts. This lab allows 256 processes, 1792 MiB RAM and
180 seconds by default to cover 200 clients and repeated sweeps. Explicit `DRILL_TIMEOUT` values still use 1–90 seconds.

The [diagnosis lab](diagnose.md) also mounts one writable disposable file for a 48 MiB synthetic heap. Use a disk-backed
checkout with direct I/O. The runner limits file size to 64 MiB and removes the file on exit.

In the [planner lab](planner.md), vary one factor at a time. Compare executed plans and scalar results before, during
and after each change to skew, statistics or settings.

In the [budget lab](budget.md), compare peak backend memory and connection counts with projected demand. Follow
temporary files and heap and index space through churn and concurrent vacuum.

Use the [live process lab](executor.md#follow-a-live-query) to trace a parallel query from connection to disconnect and
compare activity with logs and Linux process samples on both pinned releases.

For the [executor investigation](executor.md), change the sort key to the unique receipt ID, create a matching B-tree
and repeat the ordered plan without disabling any scan. Predict and record the child row count for LIMIT 30. Explain
what would make a full sort preferable.

## Physical cutover on PostgreSQL 17

Run `./fieldwork/run.sh physical`. The [private Compose project](physical.yaml) gives two PostgreSQL 17 servers
independent temporary data directories and a third container runs the client. A streaming base backup seeds the standby.
Predict what happens if a payment commits but the cashier loses the reply just before the move.

1. **Measure lag.** The [client script](physical.sh) pauses WAL replay and submits 10,000 payments plus the uncertain
   request. With the only writer idle, record the source flush LSN and the byte gap to standby replay. Why would a
   streaming connection alone be insufficient? Resume replay and verify it reaches the recorded LSN before proceeding.
2. **Fence and switch.** The [worker](pair.sh) stops the source and checks its container exited. Expect a failed
   connection through the old checkout service. The client promotes the standby, rewrites its libpq service file and
   checks the cashier's fresh connection against the destination address and recovery state. In production, keep the
   former writer fenced against automatic restart until it has been rebuilt or safely rejoined.
3. **Reconcile.** Locate the uncertain payment before retry. Its request ID is the primary key, so retrying with the
   same ID and amount must insert zero rows. Verify a fresh write succeeds and every expected ID has exactly one row
   worth seven cents times its ID. Explain what would happen if the cashier retried with a new ID.

Compose removes the containers and the private network on exit. Repeat independently with
`DRILL_ROWS=27500 ./fieldwork/run.sh physical` (1 to 100,000 initial payments). Predict the final count and compare lag
in bytes across runs.

## Logical cutover from PostgreSQL 17 to 18

Run `./fieldwork/run.sh logical`. The [Compose override](logical.yaml) enables logical WAL on the private source.
Predict the first new payment ID on 18 if a cashier cancels the last order on 17.

1. The [script](logical.sh) publishes payments and attempts an update. The identity column generates IDs, but the
   publisher needs a key to identify the old row. Verify the rejection, then find the primary key in the schema copied
   to 18. A new sale enters on 17 while the subscription starts. Wait for table readiness and the sale on 18.
2. Apply the nullable counter column on 18 first and then 17. Logical replication carries the subsequent update and
   delete. DDL needs its own deployment plan.
3. Keep one sale open. A second sale rolls back after allocating its ID. Block new cashier logins on 17, prove a fresh
   connection fails, let the open sale commit and wait for the session to exit. The cashier is the only application
   writer here. In production account for every writer, including jobs and existing pool connections.
4. Record the final committed sale on 18 and compare every row in ID order. Stop on a mismatch. After agreement, remove
   the subscription and verify slot removal. The destination sequence is still unused. Copy the source sequence
   position, which includes the cancelled sale, then enable the cashier on 18 and verify a fresh insert and read. Keep
   17 fenced after the switch. Reopening it would lose the new payment without reconciliation.

Compose removes the containers and the network on exit. Repeat independently with
`DRILL_ROWS=12345 ./fieldwork/run.sh logical` (1,000 to 500,000 seed payments). Record the matched count, last committed
ID, sequence value and first new ID. Explain which ID a reset to the largest committed key would reuse.

## Compare pg_upgrade with a logical restore

Would you move one database or the entire cluster? Run `./fieldwork/run.sh compare > compare.log 2>&1`. The
[Docker build](compare.Dockerfile) combines the cached 17.12 and 18.7 images. Allow up to 90 seconds for the build with
GNU `timeout`. The [runner](single.sh) applies `DRILL_TIMEOUT` separately to the comparison. The [script](compare.sh)
runs without networking and verifies a restored PostgreSQL 17 database against all 100,000 original inventory rows. Both
paths start there, with writes paused.

1. **Logical move.** Dump the restored database and rebuild its tables and indexes on a clean 18 cluster. This lets you
   select databases independently. Plan separately for global roles and tablespaces. The drill requires the installed
   `hstore` version to match the target default. If they differ, stop and investigate supported extension upgrades.
2. **Cluster upgrade.** Inspect `pg_upgrade --check` for loadable libraries and cluster compatibility before proceeding
   with `--copy`. This path needs both versions' binaries, matching checksum settings and space for another copy of the
   relation files. It reuses existing index contents. Keep the original files independent for rollback and leave the
   generated deletion script alone.
3. **Acceptance.** For each run, log the installed extension version and the plan after `ANALYZE stock`. The drill
   checks statistics for `shop`, compares every row and exercises the extension's aisle lookup. Compare scan type,
   estimated rows, returned rows and buffers. In one run all three plans used `shop_stock` and touched six shared blocks
   to return five rows. The limit can stop the scan early. Would a different scan alone block promotion?
4. **Rollback.** Simulate rejecting both candidates after committing test reservations on each. Restart the preserved 17
   cluster, verify the complete baseline and reserve one unit. A fresh connection must see nine units. Real orders
   acknowledged on 18 would need reconciliation before reopening 17.

Docker removes the container and all four data directories on exit. The build cache contains only software. Repeat with
`DRILL_ROWS=12345 ./fieldwork/run.sh compare` and justify a choice for a large cluster with a short maintenance window.
Compare with the live logical cutover above if writes must continue through the initial copy.

## Moving between servers

For a comparison under ongoing checkout traffic, run the [live cutover lab](cutover.md). It extends the moves below
through rollback after the new writer has acknowledged sales.

From the repository root, run `./fieldwork/run.sh move` with Docker Compose. It starts an isolated PostgreSQL 17 source,
PostgreSQL 18 destination and PostgreSQL 18 client. The servers have separate temporary data directories and no
published ports. The wrapper removes the project on exit. The course stack can keep running.

### How long should the market close?

Before running, estimate a downtime budget and predict which phase will benefit most from four workers. Read
[the experiment](move.sh). Each trial uses the same 100 merchants and 100,000 receipts split across eight partitions, a
directory archive (`-Fd`) and a fresh destination database. One job runs serially. Four jobs let PostgreSQL process
separate tables concurrently. A parallel dump needs one extra connection for its leader.

Save stdout and compare the following measurements for each trial.

| Measurement                    | What the script measures                                                                         |
| ------------------------------ | ------------------------------------------------------------------------------------------------ |
| `dump_ms`, `restore_ms`        | Wall time for each PostgreSQL command                                                            |
| `downtime_ms`                  | From requesting a write freeze through validating both copies and reopening the source           |
| `elapsed_ms`                   | The same window plus collecting storage measurements                                             |
| `source_bytes`, `target_bytes` | Database sizes from PostgreSQL, including indexes                                                |
| `archive_bytes`                | Allocated space for the compressed directory archive on the client's temporary memory filesystem |

This is a rehearsal. The only client opens fresh connections and checks that the source defaults to read-only. A
production cutover also needs to drain existing writers and prevent clients from overriding that default. Neither trial
switches production traffic. Each must match the original ordered rows and per-merchant totals byte for byte.

Repeat with `DRILL_ROWS=250000 DRILL_FIRST=parallel ./fieldwork/run.sh move`. Choose 1,000 to 500,000 receipts. To
isolate order effects, repeat at the same size with `DRILL_FIRST=serial`. Calculate the time saved, if any, and choose a
method that meets your downtime and space budgets. Explain how worker overhead, warm caches and a single large
unpartitioned table could change the decision.

### Move one business schema

The [second exercise](selective.sh) moves fulfillment without copying payroll. Before reading the repair, list what a
schema-filtered dump might omit. Predict which external objects and cluster roles must exist for a working restore. Save
the failed restore, the dependency repair and the access checks. Explain why an application login needs both schema
access and table privileges and why ownership matters for later DDL. On the repeat run, verify that the changed data
still passes the application checks and that payroll remains outside the transfer.

## Recovering an interrupted migration

Run `./fieldwork/run.sh transfer` from the repository root. It uses the same isolated PostgreSQL 17 → 18 topology as the
performance drill with a fresh checkout database. Save stdout. Before each stage, predict which server can accept orders
and what a retry could duplicate.

1. **Denied restore.** Inspect [the transfer script](transfer.sh). The schema exists on the target, but the loader has
   no write privileges. Identify the missing table privilege and explain why restoring an identity sequence also
   requires access to that sequence. Check that the loader role is removed after the retry.
2. **Broken connection.** A temporary trigger pauses the restore at the midpoint order. The drill finds that specific
   `COPY` in `pg_stat_activity` and terminates its backend. Record the PID, the order ID and the committed count. The
   data restore runs in a single transaction. This interruption occurs before `setval`. Sequence changes can survive a
   rollback, so check sequence state separately before retrying.
3. **Retry.** Inspect the source snapshot comparison, the restored IDs and the application login's count, total and
   maximum ID. Why could an aggregate match while individual orders differ?
4. **Fallback.** Follow [the routing and reconciliation steps](fallback.sh). First abandon the candidate before it
   accepts writes. Then complete a cutover, let customers order on the destination and return to the source. Record
   which writes must travel in each direction. Explain how a stale client is fenced, how a conflicting request is
   detected and why the next generated ID is safe after replay.

Repeat with `DRILL_ROWS=75000 ./fieldwork/run.sh transfer` and predict the final order count before reading the output.
Require successful reads through the application role and rejection of stale writes. Keep the evidence from both runs.
This exercise uses one checkout client, fresh connections and insert-only orders. A live service also needs to drain
in-flight writes, handle pooled clients and account for updates, deletes and external payment effects.

## Connections and overload

Run `./fieldwork/run.sh connections`. Budget three server connections across two app replicas and one reserved superuser
slot. Assume no other clients. Predict each pool's maximum size and what an extra ordinary login will see.

The [drill](connections.sh) uses a persistent psql connection as a one-slot transaction pool. One replica locks the last
order. The other hands the same backend to successive requests. Record its PID and the tenant visible after `SET`, then
after cleanup and `SET LOCAL`. Why would relying on a previous request's session settings be unsafe?

Save the rejected login and the fresh administrator's cancellation under load. Compare the two cancellation messages
with SQLSTATE 57014. Only lock timeout 55P03 triggers a retry, with 100 ms and 200 ms pauses before attempts two and
three. Verify zero committed charges after exhaustion. Once the lock clears, a new request must charge the first and
last orders exactly once each on the original backend. The disposable container exits and removes its cluster.

Repeat with `DRILL_ROWS=81 ./fieldwork/run.sh connections` (2 to 10,000 orders). Record the changed IDs and explain how
another app replica or an ordinary monitoring login would change the connection budget.

## A queue with two clerks

Run `./fieldwork/run.sh contention`. Predict which of two jobs SKIP LOCKED can claim while job 1 is locked. The script
waits until pg_blocking_pids identifies a blocker before releasing it. Save both PID pairs, the wait event, the
savepoint outcome and SQLSTATEs 40P01 and 40001. A deadlock victim can vary. A single retry must reconsider the entire
decision and leave one keeper on duty. In a copy, impose the same lock order on both workers. Replace the deadlock
assertion with a check that both commits succeed. Explain why skipping a busy job can starve it.

## Security, old snapshots and failover

Run `./fieldwork/run.sh operations`. First sketch who may see east and west receipts. Use the printed psql privilege
matrix to identify the owner, grants inherited by new tables and the row policy. Both roles must see only their sale,
fail to read a protected catalog and fail cross-tenant inserts with 42501. Explain the owner bypass and why pg_catalog
precedes the application schema. Repeat with a third tenant, testing a permitted insert and forbidden reassignment.

Predict the effect of a repeatable-read snapshot on VACUUM FREEZE. Compare the two verbose reports, old and current
totals, frozen transaction age, WAL distance and checkpoint position. WAL is cluster-wide. A single run cannot attribute
all bytes to one row. Repeat after releasing the snapshot earlier. Record why a checkpoint alone cannot release a
snapshot.

The run restores a custom dump to a new database and checks a tenant read. It also exhausts a role's one-connection
limit and verifies service after disconnect. Predict what a paused physical standby will read. Save its byte gap, the
primary flush target and the promoted rows. The script waits for replay, stops the old primary, promotes and writes.
Repeat with a larger insert burst and check the exact IDs after catch-up. Describe the data-loss window if promotion
happens before catch-up and how you would prevent two writable primaries.

## Rotating access and replacing a failed primary

Run `./fieldwork/run.sh availability > availability.log 2>&1`. Administration and replication use local sockets. The
clerk opens fresh TLS connections over loopback inside the isolated container. Predict which requests survive if the
server fails just after committing a charge and the clerk never receives the reply.

1. **Audit access.** The [drill](availability.sh) checks role attributes and effective privileges. The clerk can read
   and insert charges. Save the 42501 failures for deletion and table creation. Record the old password rejection after
   SCRAM password rotation. Compare both certificate fingerprints and the negotiated TLS versions. After the server
   reloads its key and certificate, `verify-full` must reject the old trust file and accept the replacement. Explain why
   rotating a password alone leaves existing sessions open.
2. **Fence and promote.** Record the replay position after the last commit. The drill stops the primary immediately,
   moves its data directory out of the startup path and verifies a refused connection before promoting port 5433. This
   works on one isolated host with no supervisor. Explain why a refused connection alone cannot rule out another writer
   during a network partition. What could be lost if the standby had fallen behind?
3. **Reconnect and rebuild.** The clerk treats the last reply as lost and retries the same request ID on 5433. A fresh
   physical backup becomes the standby on 5432. Save its replay position after one more charge, the read-only rejection
   (25006) and both reconciliation results. Require one charge per request, each worth seven times its ID in cents. Why
   would checking just the total miss some errors?

Docker removes the clusters, quarantined files and keys on exit. Repeat independently with
`DRILL_ROWS=79 ./fieldwork/run.sh availability > availability-repeat.log 2>&1` (2 to 10,000 initial charges). Predict
the retried ID and final count before inspecting the evidence.

## Losing the order server

Set the recovery point objective (RPO) to at most five seconds of lost work and the recovery time objective (RTO) to 30
seconds from failure to a verified service. Predict which restore includes the order booked after both the dump and base
backup but before the archived `dispatch` point. A final order commits outside that archive.

```sh
./fieldwork/run.sh backups > backups.log 2>&1
DRILL_ROWS=7500 ./fieldwork/run.sh backups 18.7 > backups-repeat.log 2>&1
```

The [wrapper](backups.sh) defaults to 17.12. Cache both Linux amd64 images for the repeat. Each stage has its own
`DRILL_TIMEOUT`. All containers run offline. A read-only helper holds two separate Linux tmpfs volumes across container
removal. Follow the [backup job](backup-stage.sh) and record the following evidence.

1. A custodian creates a disposable OpenPGP key pair. The source gets the public key on the 128 MiB backup volume. It
   has no mount for the 1 MiB private key escrow. The custodian exits before the source starts.
2. Save the retention result and archived segment. The source takes three encrypted custom dumps with cluster globals,
   starting with an empty shop and then one order. The latest also carries a streamed base backup and expected digests.
   The archiver encrypts each completed WAL file separately. A forced switch seals the dispatch segment. The source
   waits for archive success and checks both retained files before removing the oldest. All archived WAL stays
   available.
3. After source removal two clean containers import the escrowed key independently. Both mounts are read-only. One
   restores globals as a bootstrap administrator, loads the current dump and tests the previous dump in another
   database. The other checks the base manifest with `pg_verifybackup` and replays WAL through dispatch. Why would the
   manifest alone fail to establish that dispatch is reachable?
4. Compare clerk reads, grants, count, total, duplicate and invalid amount rejection and next generated ID. Explain any
   sequence gaps. Each restore compares a SHA-256 digest of all order fields in ID order with the matching source state.
   The fixture has no competing writers during capture.
5. Compare `lost_orders` with `loss_window_ms` (last recovered booking to failure) and `elapsed_ms` (failure through
   startup, decryption, restore and checks). The booking clock approximates the commit point here. Idle time can inflate
   the window. A successful restore may miss either budget. Escalate misses before approving a recovery plan.

Repeat with `./fieldwork/run.sh backups 18.7 delayed`. Six idle seconds before the final booking should change both RPO
verdicts without changing the lost counts. Substitute `wrong-key`, `changed-row` or `missing-dump` for `delayed`.
Predict which check stops each run. Look for failed decryption, a digest mismatch after a timestamp edit that preserves
the total, or blocked expiration when the latest bundle disappears. Compare the [automated checks](../tests/backups.sh).

This simulates off-site storage on one Docker host. The wrapper removes both volumes on exit. The unprotected test key,
writable backup destination and file presence checks cannot establish independent custody, immutability or site
survival. For a real exercise use separately administered storage and key custody, verify restores before expiring
dependencies and include incident detection, infrastructure provisioning and client cutover in the recovery clock.

## An independent recovery point

Before running `docker compose --profile fieldwork run --rm recovery`, predict the effect of an immediate stop with
receipt 2 uncommitted. Inspect the recovery log and compare the named close with the crash result. For a second run,
assume receipt 3 was accepted before a late boat and receipt 4 afterwards. Write down the surviving IDs before running
`docker compose --profile fieldwork run --rm -e TARGET=late_boat recovery`. The script checks exact membership after
promotion. Explain the difference between the uncommitted receipt and the committed receipt outside the recovery target.

## Recovering deleted and corrupted receipts

Run `./fieldwork/run.sh corruption > corruption.log 2>&1`. A clerk deletes receipt 2 and the last receipt and zeroes
receipt 3 in one commit. Later valid work changes receipt 1, reuses ID 2 and adds a sale. Before reading the
[repair script](corruption.sh), predict which recovered rows to merge and which live values must survive.

Record the failed backup check, missing WAL filename, bad transaction ID and both recovery stops. Explain each limit.

- An unreadable control file disqualifies that backup for every target. Use a separately verified copy.
- With a readable base and a gap after `opening`, the opening point remains reachable. Recovery from this base cannot
  cross the gap, even with later segments present. Opening misses a seven-coin correction to the last receipt.
- Returning the segment lets a separate cluster stop just before the bad commit. Compare its three affected rows with
  the live ledger. The repair locks out writers, checks for unexpected changes, retains the replacement receipt and
  validates every ID and amount before commit. The fixture supplies an independent record of the approved writes.

Escalate to the incident lead and backup owner if the required segment or a usable base is unavailable, the recovery
point misses the loss budget or later writes cannot be reconciled. Preserve the source and logs. Never skip WAL or
overwrite a disputed row. Repeat independently with
`DRILL_ROWS=19 ./fieldwork/run.sh corruption > corruption-repeat.log 2>&1`. Save both final counts and repair values.
Docker removes the clusters and backup copies on exit.

## Application migrations

Run `./fieldwork/run.sh rollout > rollout.log 2>&1`. Before opening the [script](rollout.sh), predict when a parcel
writer can switch from integer grams to kilograms and when a rollback would require another schema change. Save each
phase's read time in milliseconds and standby lag in WAL bytes. These are single local queries. The standby deliberately
pauses replay during backfill so you can see a backlog even on a fast machine.

1. **Expand.** A reader forces a 250 ms lock timeout (55P03). Retry after it exits with a one-second lock budget.
   Separate psql sessions exercise the old grams client and a kilograms client that falls back to grams on older rows.
   The trigger translates writes in either direction. Record the rejected conflicting weights and fractional gram
   (23514).
2. **Resume.** One seven-row batch commits. A statement timeout (57014) interrupts the next transaction before commit.
   Compare the missing count before and after retry. Explain why `SKIP LOCKED` leaves one row until the old client
   commits. Verify the backlog drains through the recorded WAL position before proceeding.
3. **Repair.** Two parcels legitimately weigh 300 g. Capture the failed unique build (23505), the invalid index and the
   concurrent replacement. Explain why the correct fix preserves both parcels.
4. **Roll back under traffic.** Two psql clients now use roles restricted to their own unit. Hold the v2 update of
   parcel 4 open. Route new work to v1, which reads the earlier 40 g and a v2 insert, then commits an 888 g correction
   to parcel 3. Explain why the next statement in the open Read Committed transaction sees 0.888 kg. Save the v1 reading
   of parcel 4 after v2 commits. What would a retry of the in-flight request risk?
5. **Redeploy and contract.** v2 updates parcel 5. On ports 5432 and 5433, compare each client's IDs and weights with
   the original fixture plus all accepted writes. Save the two verified counts. Retire v1 only after both comparisons
   succeed and the last request drains. Record the failed legacy query (42703), rejected negative weight and final count
   after one more kilograms insert.

Repeat on 17.12 and 18.7 with both [images](../manual/postgres-image.sh) cached. The default is 17.12. Choose 16 to
10,000 initial parcels. Predict the final count and compare lag and latency with the first run.

```sh
for release in 17.12 18.7; do
    DRILL_ROWS=46 ./fieldwork/run.sh rollout "$release" > "rollout-$release.log" 2>&1
    ./fieldwork/run.sh rollout "$release" wrong-unit > "blocked-$release.log" 2>&1
    echo "Expected exit 1, got $?"
done
```

The last command in each pair sends 444 kg for a 444 g request. Explain why the trigger and the equality constraint
accept it. Save the contraction refusal and verify the log ends before retirement. Identify which client needs repair
and the expected reading after correction. Docker removes both clusters on exit. Run `sh tests/rollout.sh` to check the
original, repeat and rejected runs on both releases.

## Monitoring and incident response

Run `./fieldwork/run.sh monitoring > monitoring.log 2>&1`. Predict which readings will increase with the number of
receipts. The [drill](monitoring.sh) samples each signal before a fault, at the alert and after the response. These
thresholds suit this small synthetic workload. Use workload history and service objectives to choose live limits.

| Alert                                           | Response and evidence to save                                                                                                  |
| ----------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| Receipt lookup takes at least 200 ms            | Remove the injected delay. Time the same ID again on the server.                                                               |
| One or more clerks blocked                      | Capture waiting and blocking PIDs and the wait event. Roll back the test blocker and verify the clerk gets receipt 1.          |
| Scratch table reaches 256 KiB                   | Truncate only the disposable export. Verify allocated space falls.                                                             |
| A batch generates at least 256 KiB of WAL       | Reduce the batch to one row. Compare cluster-wide WAL insert positions across each batch.                                      |
| At least 32 heap pages lack the all-visible bit | After the bulk update, run vacuum. Capture the scan phase and scanned versus total pages, then check the visibility map again. |
| Standby trails primary flush by at least 32 KiB | Resume paused replay. Wait for the recorded WAL position and compare the imported count with the expected total.               |
| Receipt dump is at least two seconds old        | Replace the stale dump. Restore in a clean database and verify updated receipts before clearing the alert.                     |

Save the final incident report. Each recovery time runs from detecting the breach through verifying the response,
including client startup and polling. Compare the WAL generated per batch with scratch space retained. Explain why a
smaller batch can still generate substantial WAL across a whole import and why a missing visibility bit alone cannot
diagnose stalled vacuum.

Docker removes both clusters and the dump on exit. Repeat independently with
`DRILL_ROWS=7500 ./fieldwork/run.sh monitoring > monitoring-repeat.log 2>&1` (1,000 to 10,000 receipts). Compare the
slowest recovery in each report and suggest a preventive change.

## Upgrades and managed services

Run `./fieldwork/run.sh upgrade` with Docker Compose. Would you promote a candidate that returns the right inventory but
cannot reserve it? Save the command and both plans before recording your decision.

1. The [rehearsal](upgrade.sh) backs up 100,000 items and verifies every row after restoring to a fresh database on
   PostgreSQL 17. A second dump from that restored database feeds PostgreSQL 18. Both servers have a separately
   provisioned application login. The dump carries its grants.
2. After `ANALYZE`, compare the two plans for the five highest SKUs in shop 1. Record the scan, sort if any, estimated
   rows, actual rows and shared blocks. A limit can stop an index scan early. In a sample run both versions used
   `shop_stock` and touched six shared blocks to return five rows. Investigate extra work on repeated runs before
   attributing a timing difference to the upgrade.
3. Both logins must return identical rows and take SKU 1 from ten units to nine and back to ten on rollback. The drill
   then revokes the candidate's column update grant. Reads still pass. Record SQLSTATE `42501` and block promotion. The
   sole client reconnects to 17, commits one reservation and verifies nine units in a new session. The candidate still
   matches the backup.
4. This fallback works before the candidate acknowledges any writes. Once it does, fence writers and reconcile those
   changes before reopening 17. See `./fieldwork/run.sh transfer` for that boundary.

Compose removes the project on exit. Repeat independently with `DRILL_ROWS=12345 ./fieldwork/run.sh upgrade`.

### Who handles recovery on Amazon RDS for PostgreSQL?

Use a Multi-AZ DB instance with one standby as a paper exercise. The Docker drill makes no cloud calls.

- [Backups](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_WorkingWithAutomatedBackups.html) cover the
  whole instance. RDS creates and retains automated backups. Your team sets the window and retention, monitors the
  latest restorable time against the loss budget and rehearses recovery.
- [Point-in-time restore](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_PIT.html) creates a separate
  instance. Your team chooses the recovery point, checks network access and parameters, reruns application checks,
  reconciles writes and switches clients only after validation. Measure time through the first successful request.
- [Failover](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.Failover.html) lets RDS switch to
  the standby and update DNS after a covered outage. Your team watches failover events, reconnects clients, checks
  uncertain commits before retrying and measures downtime. A standby can carry the same bad grant. Keep the old version
  available separately for upgrade fallback.

## Review

For each exercise require an explicit prediction, a reproducible command, actual numeric or SQLSTATE evidence, an
explanation connecting that evidence to the mechanism and one independent change that tests the explanation. Revisit any
missing item. A faster run with different results fails the correctness check.
