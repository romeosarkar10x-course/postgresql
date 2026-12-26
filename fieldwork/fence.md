# Can the other till take over?

Two tills can still reach their local servers when the replication link fails. Predict which till can sell, which
acknowledged receipt is at risk and what would happen if both servers became writers.

Cache both images as in the [backup rehearsal](operations.md#losing-the-order-server). The [driver](fence.sh) runs two
servers on temporary storage in one offline container for up to 90 seconds. A Perl relay on private loopback port 5440
carries the replication traffic. Local clients and the single supervisor use Unix sockets independently.

## Decide whether to promote

Write a SQL function `promote_ok(fenced boolean, reachable boolean) RETURNS boolean`. Grant promotion only with positive
confirmation of fencing and a negative endpoint probe. Return false on unknown evidence. Try all nine combinations
including NULL. From the repository root run both sites with your trusted SQL.

```sh
for release in 17.12 18.7; do
    ./fieldwork/run.sh fence "$release" harbour decision.sql || exit 1
    ./fieldwork/run.sh fence "$release" depot decision.sql || exit 1
done
```

<details>
<summary>Example decision</summary>

```sh
cat > decision.sql << 'SQL'
CREATE FUNCTION promote_ok(fenced boolean, reachable boolean) RETURNS boolean LANGUAGE sql AS $$
    SELECT fenced IS TRUE AND reachable IS FALSE
$$;
SQL
```

</details>

## Defend the cutover

1. Find the acknowledgement for sale 1 and the refused replication reconnect after the relay stops. Both replication
   views empty while 5432 still accepts sale 2. Compare the old flush position with replay on 5433. Explain why even a
   failed client probe from the remote site would leave a split-brain risk.
2. Match the fast shutdown of 5432 to `pg_ctl status` exit 3 and `pg_isready` exit 2 before promotion. The supervisor
   controls both postmasters with no automatic restart. In a distributed deployment require independent confirmation of
   power or storage isolation and prevent restart as a writer. Withhold promotion if that confirmation is lost.
3. Compare the old timeline with the checkpoint after promotion and the parent and fork LSN in
   `pg_wal/00000002.history`. Why does the old branch extend beyond the fork? Explain why a later LSN on timeline 2
   cannot prove sale 2 survived. Compare the surviving rows after sale 3 with the independent client file.
4. Both sites use full page writes and retain 96 MB of WAL. Checksums are off in these disposable copies, explicitly
   disabled offline on 18. At harbour, hint logging was on before divergence. Find the last common checkpoint in the
   rewind log. The stopped former primary is the target and the promoted server is the source. Explain why the target
   needs WAL back to the common checkpoint and how losing it without an archive changes the plan. At depot, read the
   dry-run refusal with hint logging off. Quarantine the old data directory and take a complete streaming base backup.
   Turning on hint logging after divergence cannot supply missing history.
5. Check the restored link with 5432 following timeline 2. Both paths restore the local port and upstream settings and
   create `standby.signal` before restart. Find SQLSTATE 25006 on 5432 and a successful sale 4 on 5433. The till records
   each ID and amount only after commit. Reapply the ledger twice under the same primary keys. Match the first inserted
   ID and second empty result with both ordered copies after replay. Why would ignoring conflicts alone miss a wrong
   amount? In a real incident preserve both histories and check external side effects before retry.

Keep predictions, SQL, logs, the fork point, missing amount and proof of one writer. For a fresh attempt, explain your
decision when a controller times out while the old endpoint is unreachable.

Compare `manual elapsed_ms` from the link cut through sale 3 with the [Patroni lab](patroni.md). Separate the time spent
confirming divergence and shutdown from the automatic client's wait for the writer lease.
