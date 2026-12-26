# Can the checkout client survive an upgrade?

A stock lookup works on the candidate server. A customer still cannot reserve an item. Decide what evidence would let
you reopen checkout, and which writes a return to backup could lose. Predict the result of deleting an item that already
has a sale. Record the error code your application handles today.

## Prepare a disposable rehearsal

Use Linux amd64, the [two cached images](cutover.md), and the [Node service prerequisites](service.md). Use a standalone
Node binary without file capabilities. If Docker reports `/node: Operation not permitted`, put a plain copy first on
PATH for the current shell with
`bin=$(mktemp -d); cp "$(node -p process.execPath)" "$bin/node"; export PATH="$bin:$PATH"`. Remove that temporary copy
after testing. Keep Docker's capability restrictions in place.

Fetch the old server from the PostgreSQL Debian repository into the ignored cache. The runner checks the archive again
before mounting it read-only. It extracts the executable as postgres in a networkless container. Never expose this older
release to traffic. Only synthetic stock and sales enter the lab. Keep the terminal output before the container
disappears.

```sh
mkdir -p .patch
file=postgresql-17_17.11-1.pgdg13+2_amd64.deb
curl -fL 'https://apt.postgresql.org/pub/repos/apt/pool/main/p/postgresql-17/postgresql-17_17.11-1.pgdg13%2B2_amd64.deb' -o ".patch/$file"
(cd .patch && sha256sum -c ../fieldwork/patch.sha256)
./fieldwork/run.sh patch 17.12 accept
./fieldwork/run.sh patch 18.7 accept
```

## Choose the upgrade procedure

Read the [17.12](https://www.postgresql.org/docs/17/release-17-12.html) and
[18.7](https://www.postgresql.org/docs/18/release-18-7.html) migration warnings. Both flag potential index corruption
and unreliable earlier incremental backups. Match each REINDEX warning to your index definitions and history. Here we
conservatively rebuild the stock index on each candidate. If you use incrementals, start a new chain from a fresh full
backup after patching. The pre-change full backup here is for fallback only.

Follow [the operator script](patch.sh). For each run, verify the full physical backup with the source major's
pg_verifybackup, start a separate restored copy and compare every stock and sale row. Rehearse a clean shutdown.

- **17.11 → 17.12** starts the new executable against the same restored directory. Check both version numbers next to
  `directory=restored`. The physical format is compatible within this major.
- **17.12 → 18.7** needs a migration. Inspect the
  [18 compatibility notes](https://www.postgresql.org/docs/18/release-18.html). Run the target pg_upgrade check and copy
  into a separately initialized checksummed cluster. Confirm `directory=upgraded version=180007`. Do not run the
  suggested deletion script while fallback is open.

The old memory monitor asks for `pg_backend_memory_contexts.parent`. Verify a non-root context on 17 and the
undefined-column error 42703 on 18. Use the depth of the new `path` array to find nested contexts on 18. This tests a
depth check. A report showing parent names also needs to resolve the ancestor in the same snapshot.

## Compare the same client

1. After ANALYZE, record estimates, actual rows, shared hits and reads for the five-item self-join. The primary key
   proves each item matches only itself. Expect a nested loop on 17 and a single index scan on 18 after self-join
   elimination. Buffer counts depend on cache state. Explain why five output rows alone cannot show the work saved.
2. Inspect [the pg client](patch.cjs). It binds a key and checks a named prepared lookup before and after changing
   units. Preserve bigint strings and compute the expected value with BigInt. Number would round this price. On 17,
   explicit VIRTUAL fails with 42601. Compare the STORED column computed on write with the SELECT expression evaluated
   on read. On 18, add a VIRTUAL column computed on read and require all three totals to agree. The probe drops that
   temporary addition before comparing the full snapshot.
3. Check the constraint name on the failed DELETE. ON DELETE RESTRICT changes from 23503 on 17 to 23001 on 18. A handler
   mapping only 23503 to an existing sale could turn a business conflict into an internal error. Keep both cases covered
   during migration. Confirm a successful reservation changes 10 units to 9 inside the transaction and a fresh session
   sees 10 after rollback.

## Reject a candidate

```sh
./fieldwork/run.sh patch 17.12 deny
./fieldwork/run.sh patch 18.7 deny
```

The operator revokes only the clerk's column update grant. Require the read to succeed, the reservation to fail with
42501 and the candidate to retain every original row. Stop it before restoring the untouched backup to a fresh directory
under the previous binaries. Verify every row, commit a reservation on that copy and require a second connection to
see 9. Here a successful drill means promotion was blocked. No customer writes were admitted. After accepting orders you
would need [receipt reconciliation](cutover.md) before returning.

For a retest, hide the expected results and switch targets and policies. Submit your predictions, release checklist,
plan and driver comparisons, promotion decision, fallback evidence and the empty result of `docker ps -a` filtered by
the printed container name. Explain why an old backup cannot recover a later acknowledged sale.
