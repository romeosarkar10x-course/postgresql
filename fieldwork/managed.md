# Can checkout reopen after an RDS failover?

Two sales for 350 and 720 cents have payment receipts. A third request for 110 cents was still open when the connection
dropped. Your recovery point objective is zero lost acknowledged sales. Predict whether a successful login and an older
export are enough to meet it. Set a time budget for escalation before starting.

## Translate the operator's runbooks

Use **Amazon RDS for PostgreSQL, Multi-AZ DB instance with one standby** as the service model. The exercises use
upstream PostgreSQL pins. Check the actual Region, engine versions and supported upgrade paths before planning work.

| Self-managed step                                   | What RDS controls                                                                                                                                                                                                                                        | What the on-call team does                                                                                                                                                                                                                                                                                                             |
| --------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| [Provision, configure and secure](operations.md)    | RDS owns the host and data directory. Even the default administrator has [rds_superuser](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Appendix.PostgreSQL.CommonDBATasks.Roles.rds_superuser.html) privileges without native superuser access. | Provision through the service, restrict network access and database grants, verify TLS and check extension availability. Use a custom parameter group for supported settings. Schedule reboots for static changes. Escalate missing host diagnostics to AWS Support.                                                                   |
| [Monitor](diagnose.md) and maintain                 | RDS exposes [CloudWatch metrics](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-metrics.html) and events.                                                                                                                                    | Alert on falling FreeStorageSpace and unexpected DatabaseConnections changes. Check the same UTC window against application failures, pg_stat_activity, locks and long transactions. Tune queries, vacuum and capacity. Escalate unexplained storage or instance failures with the metric window.                                      |
| [Offline move](cutover.md) and export               | RDS runs the endpoint. The client can use [logical archives](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Procedural.Importing.html).                                                                                               | Stop writes for a final offline copy. Dump over a verified connection, encrypt and retain the archive separately, recreate owners and grants, restore into isolation and compare rows, extensions, collations, sequences and plans.                                                                                                    |
| [Physical move](cutover.md) and [recovery](pitr.md) | RDS handles physical backups and WAL. [Point-in-time restore](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_PIT.html) creates a separate instance.                                                                                         | Replace file copying and recovery.signal with snapshot restore or a restore to a UTC time within retention. Check LatestRestorableTime, network policy and keys, validate the new endpoint, then reconcile subsequent receipts. Escalate stalled restores or an unexpected gap in coverage to AWS Support.                             |
| [Logical move](cutover.md)                          | RDS gates [logical replication](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.FeatureSupport.LogicalReplication.html) through a static setting and roles.                                                           | Plan the reboot for rds.logical_replication, delegate rds_replication narrowly and track slots, WAL and lag. Copy DDL separately, fence writes and sync sequences before switching. Stop if the subscriber is behind.                                                                                                                  |
| [Failover and fencing](fence.md)                    | RDS manages standby promotion and [updates DNS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.Failover.html).                                                                                                                  | Pause workers, discard old connections and resolve the writer endpoint again. Check ambiguous commits by request ID. Escalate repeated failovers or failed reconnection beyond budget. Never start a second writable route during investigation.                                                                                       |
| [Minor patch and major upgrade](patch.md)           | RDS installs binaries and runs [engine upgrades](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_UpgradeDBInstance.PostgreSQL.html).                                                                                                         | Review maintenance and automatic minor upgrades. Rehearse a supported major change on a restored instance before requesting it. Repeat the plan, extension and client checks. Escalate failed service prechecks after fixing local prerequisites. Keep the prior copy isolated for fallback and reconcile new writes before returning. |

## Run the incident offline

Cache the [two images](cutover.md) and run from the repository root. No AWS credentials or service calls are involved.
The [script](managed.sh) uses a single disposable cluster. It terminates a backend to reproduce the client disconnect.
It cannot measure provider downtime, DNS propagation or managed backup availability. A separate operator mistake deletes
sale 1 in the last two scenarios.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh managed "$pin" reconnect
    ./fieldwork/run.sh managed "$pin" loss
    ./fieldwork/run.sh managed "$pin" gap || test "$?" = 3
done
```

1. Confirm the exporter's server file read fails with 42501. Follow the custom pg_dump archive of public.sales while the
   second transaction is open. This table has no external dependencies. The archive lives on temporary storage and
   disappears on exit. A real recovery plan needs a durable copy and regular restore checks.
2. Compare the observer's idle checkout transaction count before and after the simulated event. Explain how that count
   can fall from one to zero both when receipts agree and when a row is gone. A fresh client must compare every key and
   amount against the independent journal. Sale 3 never committed here. Resolve payment status before retry.
3. In **reconnect**, both acknowledged rows survive. In **loss**, keep traffic stopped. Inspect the separate database
   restored with pg_restore under the recovery owner. It has sale 1 alone. Replay approved receipt 2 and verify exact
   equality. Reapply application grants, run a write canary and get routing approval before any real switch.
4. In **gap**, the same replay lacks authorization. Expect exit 3. Preserve both copies, request a provider restore from
   just before the deletion if covered, and ask the incident lead to approve reconciliation. Failover alone cannot
   reverse a committed deletion.

For an independent retest, hide the decisions and use the other pin. Submit the export boundary, observed sessions,
receipt comparison, elapsed time against budget and proposed recovery. Draft a redacted support case with the instance
identifier, Region, UTC event window, impact, client errors, relevant metrics and checks already attempted. Identify
which decision needs application owner approval. Verify the printed container is absent from `docker ps -a`.
