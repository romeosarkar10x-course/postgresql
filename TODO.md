# Production PostgreSQL training

Pick this up after the core course. Start with the existing [production skills path](README.md#production-skills-path)
and [operations labs](fieldwork/operations.md). They already cover logical restores, point-in-time recovery, a live
migration, contention, roles and failover. Keep new rehearsals on disposable infrastructure with synthetic data.

## Next rehearsals

- [ ] **Backups and restore drills**. Set a recovery point objective (acceptable data loss) and a recovery time
      objective (acceptable downtime). Automate logical and physical backups, archive WAL, encrypt an off-site copy with
      separately recoverable keys, and test retention. Restore on a clean host and verify roles, sequences, constraints,
      row counts and application reads. Record actual loss and elapsed time.
- [ ] **Accidental deletion and corruption**. Recover to just before a bad transaction in a separate cluster. Reconcile
      later valid writes before merging recovered rows. Rehearse a missing WAL segment and an unreadable backup.
      Document which recovery points remain reachable and when to escalate.
- [ ] **Application migrations**. Run old and new app versions together through an expand, backfill and contract
      sequence. Enforce lock budgets, resume an interrupted batch, handle an invalid concurrent index and rehearse
      rollback before dropping old columns. Track latency and replication lag.
- [ ] **Connections and overload**. Size a pool under a connection budget. Test transaction pooling with session state,
      cancellation, timeouts and bounded retries. Verify that saturation leaves an administrative connection.
- [ ] **Monitoring and incident response**. Establish a baseline for query latency, locks, disk and WAL growth, vacuum
      progress, replication lag and backup age. Trigger each alert, verify the runbook and write a short incident report
      with measured recovery times.
- [ ] **Security and availability**. Rotate credentials and TLS certificates, audit least privilege, fence a failed
      primary before promotion, reconnect clients and rebuild the standby. Check for missing or duplicated writes.
- [ ] **Upgrades and managed services**. Rehearse a major-version upgrade on a restored copy. Compare plans and
      application behavior, prove the fallback path and map backup, restore and failover responsibilities to a managed
      service.

For each rehearsal, save the failure scenario, commands, expected invariant, observed evidence and cleanup steps. Repeat
on changed data without the walkthrough before marking it complete.

## Practice before the rehearsals

Filter **Operations** by **result** and search for these IDs. Each report grades SQL against visible and hidden incident
data. Record the live evidence above separately before marking a rehearsal complete.

| Rehearsal    | Report ID             | Decision                                           |
| ------------ | --------------------- | -------------------------------------------------- |
| Backups      | `recovery-objectives` | Which drills exceeded the loss or downtime budget? |
| Corruption   | `wal-continuity`      | Where does the readable archive stop?              |
| Migrations   | `rollout-parity`      | Which rows block cutover?                          |
| Connections  | `connection-reserve`  | How many connections can each replica use?         |
| Monitoring   | `alert-duration`      | How long did each incident last?                   |
| Availability | `promotion-ledger`    | Which requests have missing or duplicate effects?  |
| Upgrades     | `upgrade-canary`      | Which checks block promotion?                      |

## Database migrations between servers

Keep this separate from changing an application schema in place. The first browser lab, `migrate-shop`, covers a
maintenance window with writes stopped, a custom archive and a PostgreSQL 17 → 18 restore in separate containers. Use
synthetic fixtures and independent storage for every follow-up.

- [ ] Compare serial and parallel dump/restore on a larger dataset. Measure downtime, disk usage and elapsed time.
      Rehearse a selective schema move with dependencies, ownership, grants and extensions.
- [ ] Move between same-major-version servers using physical replication. Measure lag, fence the old primary, switch the
      application endpoint, and verify client reconnection and exactly-once effects.
- [ ] Move across major versions with logical replication while writes continue. Prepare schema and replica identity,
      account for DDL and sequences, drain writes, prove catch-up, synchronize IDs and cut over.
- [ ] Interrupt a transfer, provoke a permission failure and retry safely. Validate the source, destination and
      application reads. Rehearse fallback both before cutover and after fresh writes reach the destination.
- [ ] Compare pg_upgrade with a logical move on restored copies. Check extension compatibility, refresh statistics,
      compare plans, and preserve a tested old cluster for rollback.
- [ ] Repeat with changed data without the walkthrough. Capture source and target versions, migration commands,
      integrity checks, downtime, failures and cleanup evidence.

## Browser labs

- [ ] Extend disposable environments to the other rehearsals above. Add a separate allowlisted template and verification
      checks for each topology. Keep the course database, host socket and credentials out of learner labs.
- [ ] Add independent retests with varied fixtures and a downloadable evidence report. Keep passwords, keys and raw
      terminal output out of stored evidence.
