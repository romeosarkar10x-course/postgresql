# Stockroom and till assessments

Use **Workshop** for three change submissions. Submit sends the entire tab to a new restricted login, including a second
dirty bin. Run all uses your own quest lab. Submit accepts up to ten table creation, alteration, insert, update, merge
or delete statements. No transaction control is needed. Each statement has two seconds. A disconnect discards the
transaction. The manifest runs twice. Rebuild your personal lab to undo exploratory changes.

## The live backfill

Predict which label a backfill can touch while a clerk holds a row lock on label 1. Run `./fieldwork/run.sh backfill`.
Check the returned rows before and after rollback against the expected lowercase milk and ink. In a copy of the script,
change the batch to wait for both labels, release the writer from another session and show that the new value survives.
Record when a second sweep is necessary.

## Three server programming commissions

Write one local SQL file containing all three definitions. Run `./fieldwork/run.sh programs ./answer.sql`. Each run
starts a private PostgreSQL 17 cluster without networking and removes it on exit. You own schema counter, which is first
in the search path. The harness supplies tills(id int primary key, balance int not null check(balance>=0)) and audit(id
int, old_amount int, new_amount int). Opening balances for IDs 1 through 3 are 12, 8 and 0.

1. Define immutable safe_fee(integer) returning integer. Round five percent of nonnegative input up to whole coins. Keep
   NULL and handle the largest integer. Revoke PUBLIC execution. Check 20 and 101 before testing overflow.
2. Write move_cash(source int, destination int, amount int) as a procedure for distinct tills and positive amounts.
   Debit then credit atomically. Report missing tills as P0002 and an overdraft as 23514. Let the caller roll back.
3. Audit every changed balance exactly once. Ignore no-op updates. Predict audit rows after moving three coins from 1 to
   2, adding one each to 2 and 3, then executing an unchanged update. A rolled-back transfer leaves no trace.

The checker tests the three behaviors together. Compare with [the reference](programs/reference.sql) after submission.
For an independent retest, change the initial balances and hand-compute both final tables before editing the assertions.
