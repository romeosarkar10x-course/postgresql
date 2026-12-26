# Recover five damaged tills

The till reports empty sales, yet dispatch is still accepting orders. How can you recover the old receipts without
replacing the newer dispatch records? Start with the [backup rehearsal](operations.md#losing-the-order-server) and cache
both images. Each command creates an offline, disposable container and a fresh base backup. Run from the root with
trusted SQL only.

## Decide which receipts to repair

Write a view `repair(id,cents)` as the planner. Both columns are integers. Return exactly one old amount for each
receipt that needs repair. The driver supplies three relations.

- `saved(id,cents)` holds the till just before the incident. Every amount was positive.
- `receipts(id,cents)` is live. Zero means a bad update in this exercise. Later positive amounts take precedence.
- `cancelled(id)` records an authorized cancellation after the incident. Keep that ID absent even when it appears in the
  restored copy.

Try your own solution before opening the example. Predict why a missing-row check alone fails on `update` and why
copying every old row would change the till total even when the final count looked plausible.

<details>
<summary>Example repair</summary>

```sh
cat > repair.sql << 'SQL'
CREATE VIEW repair AS
SELECT s.id,s.cents FROM saved s
LEFT JOIN receipts r USING(id)
WHERE (r.id IS NULL OR r.cents=0)
AND NOT EXISTS (SELECT FROM cancelled c WHERE c.id=s.id);
SQL
```

</details>

Save your solution as `repair.sql`. Keep the output of each run.

```sh
for release in 17.12 18.7; do
    for event in table truncate update delete database; do
        ./fieldwork/run.sh pitr "$release" "$event" repair.sql || exit 1
    done
done
```

## Trace the recovery

Read the [driver](pitr.sh) alongside your evidence. It verifies the base before inserting 100 receipts on 17.12 or 157
on 18.7. Each amount equals ten times the ID. Match the named restore point immediately before the fault with the
server's stop record. The archive includes later writes too. A separate server on socket port 5434 promotes with
archiving disabled. The clerk must see every original receipt through two views there, while the later dispatch ID must
be absent. Explain how these checks catch a stop too early or too late.

| Event      | Evidence to collect                                                                                                                                      |
| ---------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `table`    | `DROP TABLE CASCADE` removes receipts and both dependent views. Inspect the three names in the schema dump and explain how the clerk gets access again.  |
| `truncate` | The table survives empty. Identify the new sale and a corrected amount that must survive refilling it.                                                   |
| `update`   | Every amount becomes zero. Identify which live row replaces a damaged value before your repair.                                                          |
| `delete`   | Find the flushed WAL position and the zero count after the streaming standby on 5433 replays through it. Why would promoting it still leave sales empty? |
| `database` | The market database disappears. Trace the schema dump with database creation and locate the later dispatch record in the separate postgres database.     |

Dispatch commits on the original cluster before recovery. For the two drops the script holds the later till requests
until the schema is back. Otherwise it commits them before starting the recovery copy. A clerk corrects a sale to 81
cents, a new sale adds 92 cents and one customer cancels. The corrected and cancelled IDs vary by release. After the
fault, the driver models a cancellation request from an external system. The request still applies if the table was
empty when it arrived.

The driver stages only the recovered receipts and compares your proposed rows in both directions with the expected
repairs, including duplicates. It upserts the accepted set in one statement. This fixture has a single writer. For a
busy till, explain how you would prevent a sale between checking your proposed rows and applying them. Try omitting the
cancellation filter and check that the driver rejects the plan before the upsert.

## Report the cost

For each run record the event, target LSN, stop record, lost orders, loss window, elapsed milliseconds and both
verdicts. Compare against the same five-second recovery point objective and 30-second recovery time objective as the
backup rehearsal. The clerk checks IDs and amounts against the expected final sales. A wrong amount counts as a lost
receipt. The loss window runs from the earliest missing batch acknowledgment to the observation after repair, with zero
for complete recovery. A second read hides the newest sale at a simulated 5,001 milliseconds after acknowledgment. Check
that it detects one missing sale over the limit. Require zero lost receipts even if the time budget allows a gap. The
recovery timer starts just before the destructive statement and includes archive completion, recovery, repair and live
checks. These small temporary clusters measure this drill only. Which steps would scale with the size of the database or
the WAL backlog?
