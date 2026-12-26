# Which parcel receipts can you restore?

The night shift plans to keep only the newest backup. A directory called `tip` looks complete, yet one of its heap files
starts with `INCREMENTAL.`. Predict what would happen if you kept only that directory, or replaced its parent with the
full backup. You need the [backup rehearsal](operations.md#losing-the-order-server) and recursive queries.

## Stop unsafe expiry

Write a view `protected(name)` as the keeper. Start with every row in `targets(name text)`. Follow
`edges(child text, dependency text)` until you have all the required names. Include the targets themselves. Return each
name once. Ignore unreachable branches, even if they have dependencies. The driver populates both tables **after** you
create the view. Try your solution before opening the example.

<details>
<summary>Example policy and runs</summary>

```sh
cat > harbour-incremental.sql << 'SQL'
CREATE VIEW protected(name) AS
WITH RECURSIVE needed(name) AS (
    SELECT name FROM targets
    UNION
    SELECT dependency FROM edges JOIN needed ON child = name
)
SELECT name FROM needed;
SQL
./fieldwork/run.sh incremental 17.12 harbour harbour-incremental.sql
./fieldwork/run.sh incremental 18.7 depot harbour-incremental.sql
```

The seed keeps the tip itself. Each iteration walks one edge toward its inputs. UNION discards repeated names.

</details>

## Run and read the evidence

Cache both [pinned images](../manual/postgres-image.sh). From the repository root, run
`./fieldwork/run.sh incremental 17.12 harbour YOUR.sql`. Submit trusted SQL only. The [driver](incremental.sh) uses one
network-isolated container with temporary storage. Each invocation starts from scratch.

1. Start with 10,000 parcels. Commit receipt 10 and change parcel 10 before the full backup. Repeat with 11 and 12
   before two successive increments. Each `pg_basebackup --incremental` gets the immediately preceding manifest. Compare
   the `summary` rows by timeline and LSN range. With `summarize_wal` enabled the server tracks changed blocks between
   backup starts. Both increments must contain an incremental parcel heap file. If summaries age out before the next
   backup, take a new full backup and revisit `wal_summary_keep_time` and your backup interval.
2. Read each `ALERT` before the expiry line. The runner tests a switch to the middle target and back. The policy
   protects the tip, both ancestors and two individual files in the tip. The runner checks each path exists and uses a
   local console alert to block deletion. Only an unrelated duplicate of the full backup can expire. This small graph
   represents the proposed deletions. A real inventory must also account for all manifests, files, retained branches and
   archived WAL through every promised target.
3. The source shuts down. On a clean copy, `pg_combinebackup` takes full, middle and tip in chronological order.
   `pg_verifybackup` checks the inputs and the reconstructed backup, including WAL parsing. A new server starts from the
   result. Check the receipt list and explain why checking every parcel label matters as well.
4. Each fault starts from a new copy of the original chain. Match the error with the newest verified, bootable backup.
   Here the only targets are the three backup endpoints. Each backup includes its own recovery WAL (`-X fetch`).
   Summaries cannot replay transactions. There is no continuous archive to roll an older backup forward.

| Fault                                   | Evidence                                 | Last harbour receipts |
| --------------------------------------- | ---------------------------------------- | --------------------- |
| None                                    | Combined tip starts                      | 10, 11, 12            |
| Missing middle                          | Full starts at the wrong LSN for the tip | 10                    |
| Changed bytes in the tip heap increment | Manifest checksum mismatch               | 10, 11                |
| Removed tip WAL segment                 | WAL parsing fails                        | 10, 11                |

As a negative control, return only the rows in `targets`. The runner should stop before expiry and name the first
unprotected parent. Then close the example and solve the depot case on 18.7 with receipts starting at 70. Save the
version, site, commands, predictions, summary ranges, alerts, failing paths, diagnostics and restored IDs. Explain how
the missing parent changes the result compared with a damaged tip. Check the printed container name has disappeared from
`docker ps -a`. Reviewers should require the correct cutoff for each case, a reason for each alert and evidence that the
unrelated branch expired. Rerun to reset.
