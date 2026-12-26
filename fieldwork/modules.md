# Follow a dispatch through server modules

A dispatch server starts two workers. One fails. Can the other stay up while a courier submits a parcel, an output
plugin reads committed changes and the archiver retries a WAL segment? Predict which processes should exit after each
error and which should wait for shutdown.

Use the [parcel counter build prerequisites](pgxs.md#build-and-run), including trusted source archives and both cached
images. The [builder](build-pgxs.sh) stages separate libraries for each major. Run from the repository root.

```sh
sh fieldwork/build-pgxs.sh /path/to/archives
./fieldwork/run.sh modules 17.12
./fieldwork/run.sh modules 18.7
```

Run `sh tests/modules.sh` after edits to rebuild against the cached debug servers and check container cleanup. Supply
the archive directory for a first build. Keep these examples inside the [disposable fixture](modules.sh). It starts a
private server with assertions, Unix sockets and temporary storage. Never enable its validator or archive library on a
real cluster.

## Trace each callback

1. The [language handler](modules/lab_language.c) reads the called function's body from pg_proc. A scalar, zero-argument
   text function can say `dispatch` to return `ready`. Explain why an integer declaration must fail before returning a
   Datum. Try an unknown instruction. Check the good call after both errors. This untrusted language has no session
   state or shutdown hook. The runner drops the language with its functions and then removes the handler.
2. Follow the [worker registrations](modules/lab_worker.c) from shared_preload_libraries to lab_main. One argument
   triggers FATAL and exit code 1. Neither worker restarts. Match the other PID's ready and stopped lines. SIGTERM sets
   a flag and wakes the latch during fast shutdown. Explain why the worker can sleep without polling.
3. The [output plugin](modules/lab_output.c) prints transaction boundaries and inserted table names only. Both pins
   require the library in output_plugin_libraries. A bad option fails during startup. Verify the inactive slot retains
   its confirmed position. Retry without options and expect `begin`, `parcels`, `commit` exactly once. Which insert
   rolled back? Distinguish shutdown of each decoding context from dropping the slot.
4. The [archive callback](modules/lab_archive.c) returns false on its first call. Compare the deferred and copied names
   and check pg_stat_archiver. The runner compares the retried copy byte for byte with retained WAL before shutdown.
   Find the archiver's shutdown callback. This temporary copy lacks durable publication, duplicate handling and off-host
   storage. It cannot protect a backup.
5. On 18 only, the [libpq hook](modules/lab_login.c) supplies synthetic bearer tokens for the courier login. The
   [validator](modules/lab_validator.c) recognizes two identities. Returning true means validation completed. One
   courier token lacks authorization. The dispatcher token has authorization but fails the role match. Only the
   authorized courier gets in. Check both rejections, successful login and validator shutdown. There is no external
   issuer, discovery service or real token verification in this fixture.

For a second run, insert two rows in the committed statement. Predict the number of transaction boundaries and table
names, then explain the failed stream assertion before restoring the fixture. Save both release logs, the changed
stream, your PID comparison and the reason each retry was safe.
