# Recover a full volume

Orders still reach the service after a monitor outage. Which writes can you trust? Before each run, predict whether
PostgreSQL stays online, which file will grow, what can be discarded safely and how to prove a new write works.

Cache both [pinned images](../manual/postgres-image.sh). Run only through the commands below with trusted SQL. Each
[run](quota.sh) gets a fresh offline container with a read-only root, temporary cluster and a separate empty tmpfs
mounted at `/quota`. The driver checks the filesystem, capacity, socket and cluster identity before filling it. Docker
removes the container and mounts at exit. Never practice filling a host disk or an existing database.

## Restore the alert

Write a SQL function `pressure(free_kib int, capacity_kib int)` returning text. Fire when at most a quarter of the
volume remains available, including the boundary. Otherwise clear. Inputs describe a positive capacity up to 98,304 KiB
and free space between zero and that capacity. Use the same policy across volumes. Try before reading the example.

```sh
cat > pressure.sql << 'SQL'
CREATE FUNCTION pressure(free_kib int, capacity_kib int) RETURNS text LANGUAGE sql AS $$
    SELECT CASE WHEN 4 * free_kib <= capacity_kib THEN 'fire' ELSE 'clear' END
$$;
SQL
for source in table temp log wal; do
    ./fieldwork/run.sh quota 17.12 "$source" pressure.sql
done
```

The policy runs in a separate PostgreSQL database on the uncrowded mount. The driver samples free KiB with `df`, queries
the policy and sends results through a local pipe to an inbox process. Expect an initial clear. The driver stops the
monitoring database and verifies a missed sample, then injects the fault. On monitor restart, check for `fire` before
repairs and a final `clear` after the service restarts. Calculate the free percentage at each sample. The receiver
checks local delivery only. A brief incident between samples could go unseen. How would you monitor missing heartbeats
independently?

## Triage each run

- **Table** — Follow the tablespace link to the 8 MiB yard. Compare committed heap bytes with the path in
  SQLSTATE 53100. A failed insert can still consume space. The driver moves freight to `pg_default` with
  `ALTER TABLE ... SET TABLESPACE` and checkpoints. Budget space for the copy and WAL and plan for an exclusive lock.
  Check the new path and all 832 committed rows after restart. Separate indexes need their own move.
- **Temp** — A cursor holds a spilled sort open on the 8 MiB yard. Compare `pg_ls_tmpdir` with the second sort's error.
  The failed backend releases its files before sampling. The driver rolls back the cursor transaction, checks that the
  directory empties and retries the sort after restart. Identify the query owner before cancelling work. Bound spills
  with `temp_file_limit` and review plans and concurrency before raising memory.
- **Log** — Trace two requested rotations on an 8 MiB collector mount. The retained log must contain a statement marker
  while omitting a synthetic bound parameter with `log_parameter_max_length=0`. This suppresses successful bind values.
  It cannot hide literals in SQL or sensitive error messages. The collector fills the remaining space. Logging can lose
  records even while queries succeed. The local policy expires the oldest closed file, preserves the previous file by
  checksum and leaves the active file alone. Verify a fresh message after restart. Plan retention and archival outside
  PostgreSQL before expiring real logs.
- **WAL** — The stopped cluster's WAL directory moves to a 96 MiB mount beside a 48 MiB emergency reserve. Follow
  segment switches through a PANIC. Automatic restart is disabled for observation. Release only the separate reserve and
  watch crash recovery. Never delete live WAL files. In service, restore space, check stalled slots, archiving and
  replica lag and address the cause before resuming writes.

After every restart, check the original paid receipt and a new insert. Close this guide, write another policy and run
all four cases on 18.7. Keep both transcripts, explain the different failure scopes and justify each recovery with the
observed paths, free space and alert order. Compare the [alternative and rejected answers](../tests/quota.sh).
