# Close a dispatch batch

A clerk may look up a single balance but cannot read the stock table directly. A batch operator processes pending
requests in order and keeps a rejection receipt when stock runs out. Predict what survives if an error interrupts the
operator after the batch commits. What changes if a client wraps the same call in a transaction?

## Contract

Submit a trusted SQL file. The runner installs it as `processor`, a non-login role with its own `desk` schema. The
runner supplies these tables in that schema.

- `stock(id int PRIMARY KEY, units int NOT NULL CONSTRAINT enough CHECK(units >= 0))`
- `requests` and a second table with a quoted name, each with `(seq int PRIMARY KEY, batch text, qty int)`
- `receipts(seq int PRIMARY KEY, affected bigint, state text, reason text)`

Define three routines in `desk`. Keep all executable privileges private except for the explicit lookup grant.

1. `balance(int) RETURNS int` is a stable SQL function. Return the units for one ID or NULL if missing. Allow `clerk` to
   execute it as its owner, even with a temporary table of the same name. Pin the search path to
   `pg_catalog, desk, pg_temp`. Both clerk and bystander have schema usage.
2. `pairs(int) RETURNS int` returns the number of complete pairs in a nonnegative quantity. Use an immutable,
   parallel-safe function. Keep it visible in the plan for comparison by using PL/pgSQL or a SQL function with a local
   search path.
3. `settle(text,text,boolean)` is an invoker procedure. Its arguments are the source table name, exact batch label and
   whether to simulate a post-commit failure. Use a dynamic cursor and fetch records in sequence order. For each request
   debit stock ID 1 and save the affected row count (zero for a missing ID) with NULL state and reason. On an `enough`
   violation, preserve the balance and save zero with the actual error code and constraint name. Propagate other errors.
   Close the cursor, commit even for an empty batch, then if requested delete the receipts and raise SQLSTATE P0001.
   Only the operator uses this procedure, once per batch.

## Harbour walkthrough

Stock starts at 10. In order, the selected requests ask for 3, 8 and 2 units. Predict all receipts and the final balance
before trying this example from the repository root.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-routines.sql << 'SQL'
BEGIN;
CREATE FUNCTION desk.balance(int) RETURNS int LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, desk, pg_temp
AS $$ SELECT units FROM stock WHERE id=$1 $$;
REVOKE ALL ON FUNCTION desk.balance(int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION desk.balance(int) TO clerk;

CREATE FUNCTION desk.pairs(int) RETURNS int LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE
AS $$ BEGIN RETURN $1 / 2; END $$;
REVOKE ALL ON FUNCTION desk.pairs(int) FROM PUBLIC;

CREATE PROCEDURE desk.settle(src text, label text, fail boolean) LANGUAGE plpgsql AS $$
DECLARE
    jobs refcursor;
    job record;
    n bigint;
    code text;
    why text;
BEGIN
    OPEN jobs FOR EXECUTE format('SELECT seq,qty FROM desk.%I WHERE batch=$1 ORDER BY seq', src)
        USING label;
    LOOP
        FETCH jobs INTO job;
        EXIT WHEN NOT FOUND;
        BEGIN
            INSERT INTO desk.receipts(seq) VALUES(job.seq);
            UPDATE desk.stock SET units=units-job.qty WHERE id=1;
            GET DIAGNOSTICS n = ROW_COUNT;
            UPDATE desk.receipts SET affected=n WHERE seq=job.seq;
        EXCEPTION WHEN check_violation THEN
            GET STACKED DIAGNOSTICS code = RETURNED_SQLSTATE, why = CONSTRAINT_NAME;
            IF why <> 'enough' THEN RAISE; END IF;
            INSERT INTO desk.receipts VALUES(job.seq,0,code,why);
        END;
    END LOOP;
    CLOSE jobs;
    COMMIT;
    IF fail THEN
        DELETE FROM desk.receipts;
        RAISE EXCEPTION 'simulated interruption';
    END IF;
END $$;
REVOKE ALL ON PROCEDURE desk.settle(text,text,boolean) FROM PUBLIC;
COMMIT;
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh routines "$pin" harbour harbour-routines.sql
done
```

## Trace the result

- Creation and revocation share a transaction to avoid exposing new routines through the default PUBLIC grant. Check the
  owner and grants. The clerk sees 10 even with a temporary stock row of 999. Direct SELECT and UPDATE and an unrelated
  role's call fail with 42501. The trusted schema precedes temporary objects and the caller cannot create in it. A
  definer function grants access to everything its interface permits, so review its inputs and owner's privileges. Here
  the owner has no cluster administration rights.
- An UPDATE returns two lookups. The STABLE function uses the statement's initial snapshot and reads 10. A VOLATILE
  lookup takes a fresh snapshot and sees 11. The next statement sees 11 through both. The probe rolls back. Marking a
  table lookup IMMUTABLE could freeze an obsolete answer in a saved plan.
- The pairs calculation depends only on its input. Inspect the filter on a permanent table with parallel costs lowered.
  SAFE allows a parallel scan under Gather. UNSAFE prevents parallel execution. Compare the same count in each case. The
  probe changes only the parallel label, then restores it. A plan permits workers without guaranteeing availability at
  runtime.
- An anonymous DO block can end its own top-level transaction. A function invoked by SELECT cannot commit, and neither
  can this procedure inside the client's BEGIN. Both errors are 2D000. Check the state from a fresh connection. PL/pgSQL
  BEGIN and END delimit a block and do not start a transaction.
- The cursor query quotes a single identifier and binds the batch value separately. FETCH sets FOUND. Each record takes
  its shape from the query. Read ROW_COUNT immediately after the debit. The second request fails with 23514. Its
  provisional receipt rolls back with the inner block, so the handler can insert the same key. A different check must
  escape. The cursor closes before COMMIT, outside the exception block.
- A top-level CALL commits the successful debits and all three receipts. The following DELETE starts in a new
  transaction and rolls back on P0001. Check that stock is 5 and the rejection names the constraint. Try removing COMMIT
  and explain why the error alone cannot prove anything was saved. The runner then resets the balance and receipts,
  charges three single units without interruption, and repeats with ID 1 missing. Compare each affected count with the
  final stock rows.

## Depot practice

Close the walkthrough. Implement the contract for a site with 40 units and requests for 11, 31 and 29. Predict the
snapshots, client errors and receipts. Expect checks with changed identifiers, batch labels, unrelated constraints,
missing rows and empty batches.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh routines "$pin" depot depot-routines.sql
done
```

Save the pin, site seed, prediction, commands, SQL and before/after transcripts for a failed and corrected run. Explain
each role's effective privileges, identify the snapshots and scan types, and match each durable row to its transaction
and exception boundary. Review the submitted cursor, parameter binding and diagnostics alongside the observations.
Record the container name and verify `docker ps -aq --filter "name=^/NAME$"` prints nothing after substitution. Rerun to
reset.
