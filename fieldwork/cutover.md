# Move checkout while orders keep arriving

The [server moves](operations.md#moving-between-servers) finish at handover. Here a compatibility problem surfaces
**after** the candidate takes real orders. Can you reopen the original server with every receipt intact? Set a pause
budget in milliseconds and a zero-loss target. Predict which moves can copy data while checkout remains open.

Cache both [pinned images](../manual/postgres-image.sh) with Docker for Linux amd64. Run from the repository root. The
runner builds the [two-version image](compare.Dockerfile) locally. One networkless container holds both clusters, the
client and its ledger on temporary storage. Each run has a 90-second deadline after the build. Save the terminal output
before leaving. No course data or live traffic enters this drill.

```sh
for release in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$release")"
done
for move in offline physical17 physical18 logical upgrade; do
    ./fieldwork/run.sh cutover "$move" replay || exit 1
done
```

## Decide when to open the candidate

Read the [client and switch procedure](cutover.sh). One checkout worker opens a connection per sale, waits for commit
and records the request, generated ID and hstore shop name. At each pause it drains the outstanding request and keeps
retrying the next key at the router. The operator disables login, probes with a fresh checkout connection and checks
that no checkout backend remains. With other writers, also fence jobs, pools and administrative paths. Disabling login
leaves existing sessions alive.

| Move                     | Work before pausing                                                  | Work inside the pause                                                                                          |
| ------------------------ | -------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| offline, 17 → 18         | Initialize the target and provision the role                         | Take a fresh custom dump and restore it in one transaction. A dump started earlier could miss later commits.   |
| physical17 or physical18 | Stream a base backup to a standby of the same major and pause replay | Resume to the source flush LSN, compare receipts, stop the source and promote.                                 |
| logical, 17 → 18         | Restore schema, subscribe, wait for initial sync and disable apply   | Enable apply, compare every row, drop the subscription and repair the sequence.                                |
| upgrade, 17 → 18         | Initialize a compatible checksummed cluster with matching libraries  | Stop 17, run the 18 pg_upgrade check and copy files. Keep the independent 17 directory until rollback expires. |

For the two streaming techniques, record `lag_rows` after the fence. At least three sales should be invisible on the
candidate. Require `remaining_rows=0` and exact receipt equality. A row count alone can conceal a changed payment. For
physical replay, the LSN also covers the final role and sequence changes. Logical replication here transfers table data
only. Freeze DDL and provision roles and extension files separately.

Compare the installed hstore version and the recorded ICU version of the indexed shop collation with the source. The
script requires the recorded version to match the active library on each server and reads the accented name through
hstore. A mismatch blocks this drill. In a separate migration, investigate changed ordering and uniqueness, rebuild
affected indexes and only then refresh collation metadata. Both pins use the same container libraries here. Record
whether request statistics survived (`stats_before`), then require a usable distinct estimate after ANALYZE.

A cancelled batch reserves 100 IDs beyond the last sale. The logical target needs explicit sequence repair before
opening. Copying only the maximum ID could reissue a reserved number. A physical replica may already be ahead. Check
that every new sale clears the reserved range.

## Choose a return path

```sh
./fieldwork/run.sh cutover logical redirect # expect exit 1
./fieldwork/run.sh cutover logical replace
```

After at least three new receipts, pause again, export both the full table and the post-switch rows and stop the
candidate. Observe `rollback missing`. A direct redirect would lose these orders, so the runner refuses to open the old
server. Choose between the following recoveries.

- **replay** appends the missing requests with their actual IDs. This works for a single fenced, append-only stream.
  With updates or deletes, capture the ordered changes too or rebuild from authoritative state.
- **replace** truncates and reloads this small table in one transaction. Budget for the exclusive lock and full copy.
  Both methods assume compatible schemas and a readable candidate. A lost candidate needs an independent durable record
  of its commits.

Restore sequence state, compare every receipt, refresh statistics and reopen checkout. Verify at least three fresh
orders with higher IDs. Keep both `paused_ms` values (forward and return), retry counts and the final ledger result. The
timer spans the route pause through reopening, excluding the first reconnect. These tiny local runs illustrate where
waiting occurs. Rehearse with representative data, network delays and clients before promising a downtime limit.

For a retest, choose a different method and recovery, hide the table above and explain which evidence would stop each
switch. Submit the prediction, output, budget comparison, reconciliation and cleanup check (`docker ps -a` filtered by
the printed container name). Explain why keeping the old data directory alone cannot recover new sales.
