# Can both desks pay out?

Two desks share a cash reserve across `tills(id int PRIMARY KEY, balance int NOT NULL CHECK (balance>=0))`. Harbour
opens with 100 in till 1 and 80 in till 2. A wants 60 from till 1 and B wants 60 from till 2. The combined balance must
stay at or above 100. Predict the replies and committed balances if both desks read first. What changes when the reserve
drops to 60? When is it safe to hand over cash?

## Harbour walkthrough

Implement `withdraw(till_id,amount,reserve)` for positive integer amounts and nonnegative reserves. Return true after
deducting exactly that amount from the requested till if both the till and the combined reserve allow it. Otherwise
return false and change nothing. The [runner](isolation.sh) owns the transactions. Use trusted SQL only. Cache the
images once and run from the repository root.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-isolation.sql << 'SQL'
CREATE FUNCTION withdraw(int,int,int) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    UPDATE tills SET balance=balance-$2
    WHERE id=$1 AND balance >= $2 AND (SELECT sum(balance) FROM tills)-$2 >= $3;
    RETURN FOUND;
END
$$;
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh isolation "$pin" harbour harbour-isolation.sql
done
```

## Read the transcript

Each desk keeps its own psql connection. The coordinator sends one statement and waits for that client's result and
SQLSTATE before releasing the next statement. An observer checks committed rows from a fresh connection. Each opening
line resets the fixture.

1. B adds one to till 1. A reads before and after B commits. PostgreSQL implements Read Uncommitted like Read Committed.
   Both show 100 then 101 because each SELECT takes a new statement snapshot and cannot see the uncommitted edit.
   Repeatable Read and Serializable show 100 twice. The first query establishes the transaction snapshot here.
2. Both desks now read 100 from the same till at Read Committed. A subtracts 10 and commits. B sets the balance to 100
   minus 15. That stale value loses A's debit. Compare 85 with 75 when B uses `balance-15` on the current row.
3. At Repeatable Read both desks see a total of 180. Each independently allows a withdrawal. The writes touch separate
   rows so both can commit. The resulting 40 and 20 violate the reserve. This is write skew. A relative subtraction
   alone cannot enforce a rule over two rows.
4. At Serializable find both desks holding `SIReadLock` on the tills in `pg_locks`. These predicate locks record reads
   without blocking the writes. A read a balance that B changed and B read one that A changed. No serial order can
   explain both approvals. Both functions return true, then A commits and B's COMMIT reports SQLSTATE 40001.
5. B's transaction has ended. Only A's debit survived. B starts over, reads 120, calls the function again and commits a
   refusal. With a reserve of 60 the retry instead succeeds exactly at the limit. Check both rows after each commit. Try
   removing the combined balance test. Find the incorrect reply on retry and explain the missing business rule.

The runner permits one retry for this schedule. In an application, handle 40001 at any statement or commit, roll back if
still in a failed transaction, and repeat all reads, decisions and writes with a fresh snapshot. Bound attempts and
surface exhaustion. Keep all participating writers under Serializable for this design. Dispatch a payout only after
successful commit and deduplicate by request ID if delivery can repeat.

## Depot practice

Close the example. Start with 145 and 120. Each desk requests 75 from its own till. Predict both balances for reserves
of 145 and 115. Build the same function from the contract. Expect additional checks with different requests.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh isolation "$pin" depot depot-isolation.sql
done
```

Save release, site, commands, SQL, predictions and transcripts for a failure and repair. Mark the two snapshot
boundaries, identify the missing debit, draw the two read/write dependencies and justify each retry decision from the
committed balances. Record the container name and verify that `docker ps -aq --filter "name=^/NAME$"` prints nothing
after substituting it. Rerun to reset.
