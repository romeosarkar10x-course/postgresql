# Six independent commissions

Pick one commission and start with a blank SQL file. Choose your schema behind the named interfaces. Use integer
identifiers and amounts unless specified. The checker creates a fresh PostgreSQL 17 cluster without network access, a
login named builder owning the empty lab schema, and two other logins named red and blue. All use lab first. Use SQL,
including routines, without psql commands. Your file runs as builder. Each statement has six seconds. Run from the
repository root, replacing bank and your file path as needed. First cache the
[pinned image](../operations.md#disposable-postgresql-17-terminal-labs). Keep your SQL file under 128 KiB.

```sh
./fieldwork/projects/submit.sh bank ./answer.sql first independent
```

Use assisted instead of independent if you use hints, another person's SQL or a worked answer. The local
project-attempts.tsv records date, project, round, assistance and automatic result. The script removes its container
even after a failed assertion. Keep your SQL and a separate review note. Inspect the first result before opening the
corresponding change request. Then use retest in place of first. After an assisted attempt, start a new file without
consulting the previous solution and run the independent retest.

## Banking ledger · bank

Expose accounts(id, balance), postings(token text, account_id, delta) and a procedure transfer(text,int,int,int) taking
a request token, debit account, credit account and positive amount. Start with empty tables. Each accepted transfer must
have exactly two balanced entries. Repeating an identical request must succeed without changing money. Serialize
conflicting requests by waiting for the first transaction. Reject an overdraft with SQLSTATE 23514.

The checker seeds balances 100, 0, 0 for IDs 1–3. Two concurrent copies of token a move 40 from 1 to 2 only once. A
subsequent request for 80 from 1 to 3 must fail. Verify balances 60, 40, 0, reconcile every account to its opening
amount plus postings, and show the failed request left no entries. Defend your lock order and token reuse policy.

<details><summary>After submission · two customers arrive together</summary>

Two different tokens debit account 1 for 20 and 25, sending money to different recipients. Neither update may disappear.
Check six postings, individual balances and conservation of 100. Explain recovery after a lost acknowledgment.

</details>

## Ticket reservations · tickets

Expose holds(seat text,buyer text, …) with only current holds visible and a procedure reserve(text,text,int) taking a
seat, buyer and logical minute. A hold lasts ten minutes with an exclusive end. A competing caller waits for the first
transaction and returns without error or replacement if that hold remains valid.

Kim requests A1 at minute 0. Ari competes at 1. Only Kim may hold the seat. Ari retries at minute 11 and must become its
sole holder. Repeat the test twice with fresh clusters and explain the serialization point.

<details><summary>After submission · at the exact expiry</summary>

Jo and Lee request A1 at minute 21, with Jo's transaction arriving first. Jo must win and Lee must still be able to book
B2. Describe how you would make the clock authoritative.

</details>

## Analytics warehouse · analytics

The checker creates visits(buyer int, day date, coins int). Create live views cohorts(month, buyers, retained) and
rolling(day, coins). Use the first visit's month as a date on day one. Count each buyer once and count retention only in
the immediately following calendar month. Return a trailing seven-calendar-day sum including today on days with visits.
Document how missing dates affect your frame.

On January 31, 2025 buyer 1 spends 2 and 3, buyer 2 spends 7. Buyer 1 spends 5 on February 1 and buyer 3 spends 11 on
February 2. January has two buyers and one retained. February has one and zero. Daily rolling sums are 12, 17 and 28.

<details><summary>After submission · a month without activity</summary>

Buyer 3 returns twice on March 1 for 13 and 1. Buyer 4 spends 6 on March 2. February retention becomes one. The two new
trailing sums must be 14 and 20. No refresh command is issued.

</details>

## Multi-tenant application · tenants

Expose notes(id, tenant text, body text) and a private audit(id,actor text) containing one row per update. Grant red and
blue read, insert and update access to their own notes. Reject foreign inserts and reassignment with 42501. Neither
login may read the audit. Document the owner, role matrix and search path for privileged code.

Red writes note 1 with body a, blue writes note 2 with body b. Each login may see only its own row. An unfiltered append
of ! by each must leave a! and b! and exactly two audit entries with the correct actors.

<details><summary>After submission · upgrade a live table</summary>

A new non-null integer priority column with default zero is added after both inserts. Preserve isolation and audit
behavior. Explain how to reverse the change without discarding tenant notes.

</details>

## Event ingestion · events

Create a partitioned table events(id int,day date,coins int), a replay-safe ingest(int,date,int) procedure and
expire(date) to retire data strictly before a cutoff. Handle January and February 2025 in different partitions. Replay
(1, January 1, 7) twice, then ingest (2, February 1, 9). Expect two rows, 16 coins and two physical tables. Use the
printed February lookup and rolled-back insert to report pruning, buffers and WAL. Explain the uniqueness contract for
an ID arriving on a different day.

<details><summary>After submission · retention rehearsal</summary>

Expire before February 1 inside a transaction and roll back. Both records must survive. Commit the same operation and
verify only ID 2 remains. Describe lock impact and the restore plan after an incorrect committed cutoff.

</details>

## Production incident · incident

The harness supplies dispatch(id int primary key, lane int, done boolean) with IDs 1 through 20,000, every hundredth in
lane 2 and the rest in lane 1, all unfinished. It reproduces a blocked write and prints the blocker and baseline plan.
Submit a durable SQL remediation for the slow lookup below. Preserve all rows. Return an incident report with timeline,
blocker evidence, cause, before and after plans, write cost, rollback and restore verification.

```sql
SELECT
    id
FROM
    dispatch
WHERE
    lane = 2
    AND NOT done
ORDER BY
    id DESC
LIMIT
    10;
```

The checker compares the ten IDs, checks the data and restores a logical dump into another database. The first two
answers should be 20000 and 19900. The reviewer must decide whether your remediation explains the measurements. The lock
wait and the slow scan require separate diagnoses.

<details><summary>After submission · a larger backlog</summary>

The queue grows to 90,000 records. Repeat the checks and explain whether the same access path still makes sense for the
busy lane. Record what would make you remove the change.

</details>

## Review sheet

| Gate         | Required evidence                                                                                              |
| ------------ | -------------------------------------------------------------------------------------------------------------- |
| Correctness  | Pass both automatic rounds. Reconcile counts and balances independently.                                       |
| Integrity    | Demonstrate one additional invalid input, concurrent schedule or boundary absent from the samples.             |
| Performance  | Only after both gates pass, compare equivalent work using actual plans, buffers and maintenance cost.          |
| Design       | Explain a rejected alternative, a constraint you rely on and an assumption requiring stakeholder confirmation. |
| Recovery     | Rehearse failure, record the state left behind and verify restoration or a safe retry.                         |
| Independence | Attach the attempt record and a fresh unaided retest with the changed requirement.                             |

Automatic checks verify the named examples and changed workloads. The reviewer assesses the remaining evidence. A
passing script alone does not award project completion.
