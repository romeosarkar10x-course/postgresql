# Model an order that outlives its price

“Keep receipts correct when prices change. Some orders have no receipt code. Refund events sometimes arrive first.”
Before reading on, sketch the keys. Does a missing code mean an unknown identifier or a single open basket? Can an order
contain the same SKU twice? Can a price change retroactively? When must a refund find its line?

## Choose a design

A normalized catalog can keep one immutable row per price revision and store a revision key on each line. This saves
repeated amounts but needs a join and a rule against editing referenced prices. A lookup by sale date alone rewrites
yesterday's receipt after a backdated correction. A snapshot of the agreed price on each line costs space and can
diverge from the catalog, which is useful for discounts. Here the cashier owns that snapshot. Keep orders, lines and
refund events separate. Flattening them repeats a line for every partial refund and can double its gross in a sum.
Aggregate refunds per line before joining.

For harbour use the following contract in the default public schema. Use these column names and types. Leave the tables
empty. The runner installs btree_gist. Use ordinary constraints and two ordinary views.

- Give orders an always-generated bigint identity primary key order_id. Receipt code receipt is nullable text. Reject
  duplicate known codes. Many anonymous orders may coexist.
- Key lines by order_id (bigint referencing orders) and line_no (integer). Store sku (text), qty and unit_cents
  (positive integers). Derive gross_cents as a stored bigint product. Allow repeated SKUs. Use positive integers for
  quantities and amounts throughout, with the depot exception below.
- Key refunds by order_id and event_no (integer scoped to the order). Include line_no and amount_cents (integers).
  Require the exact line by commit, allowing a refund before its line within a transaction. Protect referenced orders
  and lines from deletion. Multiple partial refunds are valid. For posted lines, coordinate new refunds through the
  function below.
- In prices, give each sku (text) nonempty daterange periods called during and integer unit_cents. Reject overlapping
  periods for the same SKU. Allow neighbors, open ends and identical dates across SKUs. All inputs except receipt are
  required.
- Expose order_id, line_no and gross_cents in line_values and sum gross_cents per order as numeric total_cents in
  order_totals through line_values. Predict which objects survive DROP VIEW line_values RESTRICT, then CASCADE, then a
  rollback. Distinguish a DDL cascade from deleting rows.

## Two clerks at checkout

Provide a volatile function post_refund(bigint, integer, integer, integer) returning void. At Read Committed, accept an
existing order ID, fresh event number, existing line number and positive amount in cents, in that order. Insert one
event if the line's cumulative refunds would stay at or below its gross. Raise 23514 otherwise. Serialize competing
calls on that line until transaction end. Include earlier imports when adding up refunds.

This contract applies to clerks using the function on settled lines. The deferred import above uses trusted direct
inserts. A deployment would also need to validate imports, restrict direct writes and prevent subsequent reductions of
the agreed gross. A row CHECK alone cannot enforce a sum over other rows.

Predict both outcomes before running. For one SKU, two clerks insert different periods sharing one day. For an order
with 15 cents refunded on line 1, one clerk requests all but one remaining cent and another requests two. Who waits?
What survives if the first commits? Repeat with a fresh SKU and with requests for four and five cents on a separate
five-cent line, this time rolling the first clerk back.

## Guided submission

Use Docker from the repository root and cache [both pinned images](../manual/postgres-image.sh). Submit only SQL you
trust. The runner executes the file as the disposable cluster owner. Each invocation starts fresh and removes the
cluster even on failure. Save your predictions and SQL separately before running.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-orders.sql << 'SQL'
CREATE TABLE orders (
    order_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    receipt text UNIQUE
);
CREATE TABLE lines (
    order_id bigint REFERENCES orders,
    line_no integer,
    sku text NOT NULL,
    qty integer NOT NULL CHECK (qty > 0),
    unit_cents integer NOT NULL CHECK (unit_cents > 0),
    gross_cents bigint GENERATED ALWAYS AS (qty::bigint * unit_cents) STORED,
    PRIMARY KEY (order_id, line_no)
);
CREATE TABLE refunds (
    order_id bigint,
    event_no integer,
    line_no integer NOT NULL,
    amount_cents integer NOT NULL CHECK (amount_cents > 0),
    PRIMARY KEY (order_id, event_no),
    FOREIGN KEY (order_id, line_no) REFERENCES lines DEFERRABLE INITIALLY DEFERRED
);
CREATE FUNCTION post_refund(bigint, integer, integer, integer) RETURNS void
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
    gross bigint;
    paid bigint;
BEGIN
    SELECT gross_cents INTO STRICT gross FROM lines
        WHERE order_id = $1 AND line_no = $3 FOR UPDATE;
    SELECT coalesce(sum(amount_cents), 0) INTO paid FROM refunds
        WHERE order_id = $1 AND line_no = $3;
    IF paid + $4 > gross THEN
        RAISE EXCEPTION 'refund exceeds line gross' USING ERRCODE = '23514';
    END IF;
    INSERT INTO refunds(order_id, event_no, line_no, amount_cents) VALUES ($1, $2, $3, $4);
END;
$$;
CREATE TABLE prices (
    sku text NOT NULL,
    during daterange NOT NULL CHECK (NOT isempty(during)),
    unit_cents integer NOT NULL CHECK (unit_cents > 0),
    EXCLUDE USING gist (sku WITH =, during WITH &&)
);
CREATE VIEW line_values AS SELECT order_id, line_no, gross_cents FROM lines;
CREATE VIEW order_totals AS
    SELECT order_id, sum(gross_cents) AS total_cents FROM line_values GROUP BY order_id;
SQL
./fieldwork/run.sh orders 17.12 harbour harbour-orders.sql
./fieldwork/run.sh orders 18.7 harbour harbour-orders.sql
```

Check the output against your predictions. CHECK accepts unknown, so removing NOT NULL admits a missing quantity. A
primary key supplies its own non-null requirement. Identity controls insertion while the key enforces uniqueness. Widen
before multiplying to avoid integer overflow. PostgreSQL 17 only supports stored generation. PostgreSQL 18 also supports
virtual generation and defaults to it, so specify STORED here. GiST combines equality from btree_gist with range
overlap. Adjacent half-open periods share no day.

The grader forces a pending violation with SET CONSTRAINTS ALL IMMEDIATE, then tries committing an unresolved refund
separately. Both must fail with 23503. Inspect the dependency output before the trial drop. A view's rewrite rule
depends on the underlying relation. RESTRICT fails with 2BP01. CASCADE removes both views while preserving the tables.
Rollback restores the views. Keep that trace and explain why selecting directly from lines in order_totals would change
it.

## Read the wait trace

The runner holds the first write open and checks that pg_blocking_pids lists the first clerk as a blocker of the second.
A committed conflicting period causes 23P01. A rolled-back period leaves the second free to commit. Check the surviving
range and price in each fresh read.

For refunds, both event numbers are unique. Without coordination both clerks can read the same old sum and overpay by
one cent. Lock the shared line first. At Read Committed the volatile function's **next SQL command** gets a fresh
snapshot after the wait, so it counts the winner's committed event and raises 23514. Combining the sum and lock in one
command risks a stale snapshot. After rollback the waiter can use the full five cents. The runner reads event numbers,
lines and amounts from a new session, fills the last cent on line 1 and tries one more cent. Predict why this approach
would need reconsideration under Repeatable Read, where later commands retain the transaction snapshot.

## Changed practice

Close the example and write depot-orders.sql from the contract. Depot reserves exactly one anonymous slot (at most one
NULL receipt) and allows a zero catalog price for samples. Charged lines and refunds must still be positive. Predict the
fate of a second anonymous order, a free catalog item and a free charged line. The fixture also changes the SKU,
quantities and date boundary.

```sh
./fieldwork/run.sh orders 17.12 depot depot-orders.sql
./fieldwork/run.sh orders 18.7 depot depot-orders.sql
```

Keep each command, SQL file, pin, fixture name, predictions and transcript, including a failed attempt and its repair.
Compare predicted charges with snapshot totals after the price correction. Record which views survive each step. Check
the printed container name with `docker ps -a --filter name=NAME` after each exit and record cleanup. Rerun from
scratch. For review, explain when UNIQUE NULLS NOT DISTINCT changes the outcome and why a missing endpoint differs from
a missing range. A reviewer should look for a concrete backdated correction in the design comparison, a counterexample
to summing after a many-to-one join and a dependency prediction supported by the logged relation names. Scripted checks
sample behavior. Keep both wait traces and reconstruct the balance after each transaction. Explain how removing the lock
permits two individually valid refunds to exceed the cap and why rollback releases capacity.

Consult the pinned [manual sources](../manual/README.md) for both releases, particularly ddl.sgml (identity, generation,
constraints and dependency tracking), rangetypes.sgml (constraints on ranges) and ref/set_constraints.sgml (retroactive
checks), mvcc.sgml (Read Committed and row locks) and xfunc.sgml (function volatility and snapshots).
