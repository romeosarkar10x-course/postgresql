# Which load wins at each dock?

Report every dock in ascending order with the ID and units of its largest load. Break ties by lowest load ID. Keep empty
docks with two NULL fields. Unassigned loads have no dock and must stay out of the report.

The runner creates `docks(dock integer PRIMARY KEY)` containing 10, 20 and 30 and
`loads(id integer PRIMARY KEY, dock integer REFERENCES docks, units integer NOT NULL)`. The harbour loads are
`(1,10,5),(2,10,5),(3,20,2),(4,NULL,9)`.

## Predict before running

Write the exact three rows. What would an inner join lose? What would change if ties went to the highest ID? For the
[SELECT cases](reference/sql-select.case) and [VALUES cases](reference/sql-values.case), cover the expected answers and
predict each result or SQLSTATE. Trace the peers in each window and mark the first repeated node in the recursive walk.
Explain what happens to the count of duplicates when you add ALL.

## Prepare once

Cache both images and put the two [pinned source archives](../manual/README.md#structure) in one directory. Replace
`/tmp/course-manual` below with that directory. On Linux amd64 use a C compiler, GNU make, Bison, Flex, Perl, tar,
bzip2, GNU coreutils and a glibc compatible with the images (for example, Debian 13 amd64).

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
sh fieldwork/build-seclabel.sh /tmp/course-manual
```

The [builder](build-seclabel.sh) checks both archives against [SHA256SUMS](../manual/SHA256SUMS) before extracting them
and builds PostgreSQL's regression module `dummy_seclabel` under ignored `.seclabel/`. Rebuild after changing pins. The
isolated runner mounts only the matching module read-only. Only sessions that set or clear a label load it. The provider
validates label names and gives no access protection.

## Harbour walkthrough

From the repository root, supply a trusted SQL file containing one read-only query. The runner invokes psql as the
disposable cluster owner with read-only transactions by default.

```sh
cat > harbour-reference.sql << 'SQL'
SELECT d.dock, winner.id, winner.units
FROM docks d
LEFT JOIN LATERAL (
    SELECT id, units FROM loads
    WHERE dock = d.dock
    ORDER BY units DESC, id ASC
    LIMIT 1
) winner ON true
ORDER BY d.dock;
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh reference "$pin" harbour harbour-reference.sql
done
```

LATERAL makes the outer dock available inside the subquery. Without it the reference fails with `42P01`. An unqualified
dock in a join with two dock columns is ambiguous (`42702`). Sorting inside the subquery selects a winner for each dock.
LEFT JOIN keeps dock 30 when that search returns no rows. The outer sort orders the report. Expect these exact CSV
records. The runner prints SQL NULL as `NULL` to distinguish it from empty text.

```text
10,1,5
20,3,2
30,NULL,NULL
```

## Read the other checks

- PostgreSQL skips nested block comments and folds unquoted Foo to foo. Double quotes preserve case, so Foo fails
  against a lone `"Foo"` (`42703`). Double an apostrophe inside a string to get one apostrophe in O'Neil.
- Multiplication binds before addition and AND before OR. Parentheses change 14 to 20 and true to false. WHERE needs a
  Boolean (`42804`). False AND unknown is false, true OR unknown is true and NOT unknown stays unknown. The unassigned
  load makes `40 NOT IN` the dock list unknown. NOT EXISTS finds no match and returns true.
- A scalar subquery returns NULL for zero rows, one value for one row and `21000` for multiple rows. MAX collapses the
  dock 10 loads to a single value.
- VALUES retains both copies of `(1,'A')`. Widths must agree (`42601`) and each column needs a common type (`42804` for
  Boolean and integer). UNION also checks widths. For three copies of 1 on the left and two on the right, UNION ALL adds
  the counts, INTERSECT ALL takes the smaller and EXCEPT ALL leaves one. Without ALL the respective counts of 1 are one,
  one and zero.
- GROUPING returns 0 for the actual NULL dock and 1 for the grand total. Selecting an ungrouped load ID fails with
  `42803`. Windows run after WHERE, so filtering there on row_number fails with `42P20`. ROWS with the ID tie-breaker
  adds the two fives separately. RANGE ordered by units includes both peers together. GROUPS with one preceding group
  includes the fives and nine at the last row, totaling 19.
- CYCLE emits the repeated 2 at depth three with a true mark and four nodes in its path. That branch stops expanding.
  Referencing the recursive term twice in a self-join fails with `42P19`.

## Trace writes on both sites

Keep your submitted report read-only. The runner executes the following writes separately on their own tables. Before
each run, predict the rows from RETURNING, the SQLSTATE for each rejected statement and the rows that a new session will
read. The outer queries sort multirow results because RETURNING alone gives no ordering guarantee.

- [INSERT](reference/sql-insert.case) starts with five units for arrival 1. ON CONFLICT uses the primary key to find the
  existing row. Add the proposed `excluded.units` to get eight at the harbour or twelve at the depot. The zero offer for
  arrival 2 fails the update condition and produces no receipt. Arrival 3 is new. Retrying it with DO NOTHING returns
  zero rows. A plain duplicate key raises `23505` and rolls back arrival 4 too. Trying to update arrival 1 twice in a
  single upsert raises `21000`.
- [UPDATE](reference/sql-update.case) uses a data-changing common table expression (CTE). The outer SELECT sees nine
  units in the base table through the statement snapshot. It reads the new balance through the CTE's RETURNING output.
  Subtracting two from every reserve would take the second below zero. The check constraint rejects the whole update
  with `23514`. Verify both balances in the next query.
- [DELETE](reference/sql-delete.case) moves one pending ID to dispatched. The INSERT reads the deleted row through
  RETURNING. Trying to move the remaining ID violates a foreign key from holds (`23503`). Explain why the failed move
  leaves both tables unchanged and which ID the depot keeps.
- [MERGE](reference/sql-merge.case) joins stock to incoming counts by ID. The first applicable WHEN wins, so a zero
  count deletes a match before the general update rule can apply. ID 3 is new and ID 4 is unchanged. Compare
  `merge_action()` with the returned units. DELETE returns the removed units, UPDATE and INSERT return new units and DO
  NOTHING has no receipt. Which actions trade places at the depot? Two source rows updating ID 3 raise `21000`.

## Follow a cursor across statements

Each cursor check uses one psql session. Before reading its expected output, sketch the ordered rows and mark the cursor
just before the first one. Move the mark after each statement and write down only the rows returned.

- [DECLARE](reference/sql-declare.case) opens two cursors on a manifest with five units at the harbour or eight at the
  depot. COMMIT closes the ordinary cursor. The one declared WITH HOLD keeps its result in this session. Compare its
  first fetch with the table after adding one unit. Why does the ordinary declaration alone raise `25P01` outside a
  transaction?
- [FETCH](reference/sql-fetch.case) reads docks in steps of ten through 30 at the harbour or 40 at the depot. FORWARD 2
  ends on 20 and PRIOR returns 10. ABSOLUTE -1 reads the last row. NEXT then returns no rows and leaves the cursor
  beyond the end. Which dock does PRIOR return now? Going backwards on a NO SCROLL cursor raises `55000`.
- [MOVE](reference/sql-move.case) advances one dock at the harbour or two at the depot without returning the skipped
  rows. FETCH NEXT reads the following dock. After moving back one, RELATIVE 0 reads the current dock. Trying to move an
  ordinary cursor after commit raises `34000`.
- [CLOSE](reference/sql-close.case) removes just inbound. Check the remaining name in `pg_cursors`, then predict the
  count after CLOSE ALL. Closing the same cursor twice raises `34000`.

## Round trip CSV

In the [COPY case](reference/sql-copy.case), write the exact header and four data records before running either site.
The first label contains a comma, so CSV quotes it. The second is SQL NULL, an unquoted empty field. The third is empty
text, written as `""`. The fourth contains double quotes, each doubled inside the quoted field.

The runner feeds the bytes from COPY TO STDOUT into COPY FROM STDIN with HEADER MATCH. Compare the imported rows with
the export, accounting for psql displaying NULL as `NULL`. A second import starts with ID 5 and then tries to read
`oops` as an integer. Predict which IDs a new session sees after `22P02`. The failed COPY rolls back its first row too,
leaving the earlier import intact.

## Trace transaction boundaries

Use five units for a harbour shipment and eight for a depot shipment. In each case, mark transaction boundaries and
predict which rows another session can read. Each call to `sql`, `expect` or `reject` opens a fresh connection.

- [BEGIN](reference/sql-begin.case) makes this transaction read-only.
  [START TRANSACTION](reference/sql-start-transaction.case) chooses Repeatable Read. Compare SHOW inside and after each
  transaction. Issuing another start command inside an open transaction does not nest it. After the first SELECT, trying
  to change isolation or switch from read-only to read-write this way fails with `25001`.
  [SET TRANSACTION](reference/sql-set-transaction.case) sets Serializable, read-only and deferrable together before the
  first query. Changing isolation after a query also raises `25001`.
- [END](reference/sql-end.case) commits a delivery and [ABORT](reference/sql-abort.case) rolls back a cancellation.
  [ROLLBACK AND CHAIN](reference/sql-rollback.case) discards 99 units and immediately begins a new transaction with the
  same isolation level. Which amount survives its COMMIT? Adding AND CHAIN to any of these three commands outside a
  transaction raises `25P01`.
- [COMMIT](reference/sql-commit.case) checks a deferred unique constraint. The second batch contains 99 and an existing
  receipt. A duplicate at commit (`23505`) loses the entire batch. [SET CONSTRAINTS](reference/sql-set-constraints.case)
  lets the transaction repair duplicate tickets before switching to IMMEDIATE. Leaving a duplicate pending raises
  `23505` at the switch. Explain why 99 is absent in both tables.
- [SAVEPOINT](reference/sql-savepoint.case) requires a transaction (`25P01`). Reusing a name hides the earlier mark.
  Which insert survives a rollback to the newer one? [ROLLBACK TO](reference/sql-rollback-to.case) keeps the target, so
  the same mark can undo two successive weighing mistakes. A missing target raises `3B001`.
  [RELEASE SAVEPOINT](reference/sql-release-savepoint.case) removes the named mark and any nested marks, so releasing
  the child next raises `3B001`. An outer rollback still discards the packed parcel.
- [LOCK](reference/sql-lock.case) holds an Access Exclusive table lock in one session. A competing SHARE request with
  NOWAIT fails immediately with `55P03`. Repeat after the writer commits and predict the units visible to the reader.

## Resolve prepared transactions

The runner enables two prepared transactions in the disposable cluster. Track the transaction identifier separately from
the rows. A prepared transaction survives its session and can keep locks until another session resolves it.

- [PREPARE TRANSACTION](reference/sql-prepare-transaction.case) leaves `stage` in `pg_prepared_xacts`. Why does a new
  reader see zero rows? Reusing the pending identifier raises `42710`. Verify that committing the original shipment
  excludes the attempted 99 units.
- [COMMIT PREPARED](reference/sql-commit-prepared.case) publishes the accepted shipment.
  [ROLLBACK PREPARED](reference/sql-rollback-prepared.case) discards the withdrawn shipment. Repeat either resolution
  and the identifier is gone (`42704`). Can this error alone tell you which outcome occurred? Check the destination rows
  and confirm that no prepared transactions remain.

## Track one connection

Draw a column for each prepared name, each setting and each stored row. Mark what survives COMMIT and what another
connection can see. Use five units for the harbour and eight for the depot.

- [PREPARE](reference/sql-prepare.case) stores a statement in this session. Read its integer parameter type in
  `pg_prepared_statements`. Reusing the name raises `42P05`. How does its lifetime differ from PREPARE TRANSACTION?
- [EXECUTE](reference/sql-execute.case) binds the shipment and then one unit more to the same INSERT. Omitting the
  argument raises `42601`. Check both receipts from a new connection. [DEALLOCATE](reference/sql-deallocate.case)
  removes one name or ALL. Removing the same name twice raises `26000`.
- [EXPLAIN](reference/sql-explain.case) plans an INSERT with RETURNING. The helper reads the operation and actual row
  count from the JSON plan. Without ANALYZE the count is absent and the table stays empty. With ANALYZE the INSERT runs
  and returns one row. Predict the stored units after trying TIMING ON without ANALYZE (`22023`).
- [SET](reference/sql-set.case) gives the session a two-second lock timeout. SET LOCAL changes it to five or eight
  milliseconds until COMMIT. A negative timeout raises `22023`. [SHOW](reference/sql-show.case) displays work_mem in
  megabytes after a setting in kilobytes. [RESET](reference/sql-reset.case) restores the three-second statement timeout
  supplied through PGOPTIONS at connection time. SHOW and RESET both reject an unknown setting with `42704`.
- [DISCARD ALL](reference/sql-discard.case) forgets the prepared statement and restores the timeout on the same
  connection. Why must the runner send it separately? Inside a transaction it raises `25001`.

## Predict which messages arrive

- [LISTEN](reference/sql-listen.case) takes effect at commit. Compare a rolled-back subscription with two requests for
  the same site. Predict the number of entries in `pg_listening_channels()`. LISTEN requires a channel name, so the
  wildcard raises `42601`.
- [NOTIFY](reference/sql-notify.case) uses two connections. The listener commits its subscription and begins another
  transaction. Once that transaction is idle, the sender rolls back one message and commits two identical messages in a
  single transaction. PostgreSQL folds the pair into one. The listener finishes its transaction and psql reports
  `5 units` on harbour or `8 units` on depot. What would change if each duplicate committed separately? An 8,000-byte
  payload exceeds the lab limit (`22023`).
- [UNLISTEN](reference/sql-unlisten.case) cancels the site subscription, then rolls back that change. Trace the
  remaining names after committing UNLISTEN arrivals and then UNLISTEN *. A comma-separated list raises `42601`.

## Follow objects through schema changes

For each independent case, draw an arrow from a dependent object to the object it needs. Before a drop, cross out
everything you expect CASCADE to remove. RESTRICT raises `2BP01` when a dependency blocks these drops. Compare your
drawing with the surviving rows and catalog lookups. A missing name gives SQL NULL through `to_regclass` or
`to_regnamespace`. Use five units at the harbour and eight at the depot.

- [CREATE SCHEMA](reference/sql-createschema.case) includes a table definition. Check its namespace and default.
  [ALTER SCHEMA](reference/sql-alterschema.case) renames the namespace. What qualified name does `tableoid` now resolve
  to? Creating or renaming to an existing schema raises `42P06`. [DROP SCHEMA](reference/sql-dropschema.case) removes
  the overflow table along with its schema under CASCADE.
- [CREATE TABLE](reference/sql-createtable.case) stores twice the default units in a generated column. Compare the
  generation and nullability flags in `pg_attribute`. Duplicate column names raise `42701`.
  [ALTER TABLE](reference/sql-altertable.case) adds a default tare to an existing row. Does the check requiring fewer
  than five units survive validation against that row (`23514`)? [DROP TABLE](reference/sql-droptable.case) takes the
  dependent totals view with it under CASCADE.
- [CREATE TABLE AS](reference/sql-createtableas.case) copies query output. Predict the copy after the source changes
  to 99. Check whether the primary key followed it and how many rows WITH NO DATA copied.
  [SELECT INTO](reference/sql-selectinto.case) creates an unlogged table. Find its relation kind `r` and persistence `u`
  in `pg_class`. Both commands reject an existing destination with `42P07`.
- [TRUNCATE](reference/sql-truncate.case) rejects the referenced table alone (`0A000`). CASCADE empties the referencing
  table too. Which ID does the next lot receive with RESTART IDENTITY? [COMMENT](reference/sql-comment.case) writes a
  column description. An unknown column raises `42703`. Compare `col_description` before and after removing the note
  with IS NULL.

## Compare live and stored results

- [CREATE VIEW](reference/sql-createview.case) exposes the updated reading immediately. Replacing the view with a text
  column in place of the integer raises `42P16`. [ALTER VIEW](reference/sql-alterview.case) renames a column, but
  reusing another column's name raises `42701`. After [DROP VIEW](reference/sql-dropview.case) cascades, which direction
  do the dependency arrows point? Explain why the raw scans remain.
- [CREATE MATERIALIZED VIEW](reference/sql-creatematerializedview.case) stores the original count even when the source
  changes to 99. A duplicate name raises `42P07`. [ALTER MATERIALIZED VIEW](reference/sql-altermaterializedview.case)
  renames the snapshot while keeping its rows. Renaming a missing column raises `42703`.
  [DROP MATERIALIZED VIEW](reference/sql-dropmaterializedview.case) removes the dependent closing report under CASCADE.
- [REFRESH MATERIALIZED VIEW](reference/sql-refreshmaterializedview.case) starts with an unpopulated snapshot.
  CONCURRENTLY fails at this point (`0A000`). Check `relispopulated`, populate it normally and add a unique index
  covering all rows. After increasing the source by one, predict the two counts either side of the concurrent refresh.

## Trace numbers and indexes

- [CREATE SEQUENCE](reference/sql-createsequence.case) starts at the shipment quantity and steps by two. A zero
  increment raises `22023`. [ALTER SEQUENCE](reference/sql-altersequence.case) restarts at the shipment quantity and
  steps by three. A restart below the minimum raises `22023`. Use `is_called` to predict the first nextval.
  [DROP SEQUENCE](reference/sql-dropsequence.case) fails while a column default depends on it (`2BP01`). After CASCADE,
  compare receipts inserted with DEFAULT VALUES before and after the drop. Which one has a NULL ID?
- [CREATE INDEX](reference/sql-createindex.case) enforces uniqueness only for active batches. Building a full unique
  index fails with `23505`. Find the surviving predicate in `pg_index`. [ALTER INDEX](reference/sql-alterindex.case)
  renames the primary key index. Check the constraint name too. A fillfactor of one raises `22023`.
  [DROP INDEX](reference/sql-dropindex.case) can remove the separate lookup index. Why does dropping the primary key
  index directly raise `2BP01`?

## Predict the stored type

Use five units at the harbour and eight at the depot. For each case, predict the type and value of every field before
looking at the expected rows. Draw a dependency arrow for each column that uses a custom type.

- [CREATE DOMAIN](reference/sql-createdomain.case) gives a carton its default count. A second definition raises `42710`
  and zero violates the check (`23514`). [ALTER DOMAIN](reference/sql-alterdomain.case) adds a check with NOT VALID. Why
  does it reject a new nine while keeping the original row? Validation scans existing data and fails too (`23514`). Find
  the false flag in `pg_constraint`.
- [CREATE TYPE](reference/sql-createtype.case) stores an integer and a Boolean in a single composite column. Read
  `(entry).units` and `(entry).fragile` separately. Reusing a field name raises `42701`.
  [ALTER TYPE](reference/sql-altertype.case) inserts packed before sent in an enum. After commit, sort the rows by
  status. How does this differ from sorting the labels as text? Adding packed twice raises `42710`.
- [DROP DOMAIN](reference/sql-dropdomain.case) and [DROP TYPE](reference/sql-droptype.case) encounter dependent columns
  (`2BP01`). Compare each row before and after CASCADE. Which column remains in each table? Check that `to_regtype` no
  longer resolves the removed name.
- [CREATE CAST](reference/sql-createcast.case) lets an INSERT assign a bundle to an integer column. Look for context `a`
  (assignment) and method `f` (function) in `pg_cast`. A duplicate conversion raises `42710`.
  [DROP CAST](reference/sql-dropcast.case) removes an explicit conversion. Dropping it again raises `42704`. Explain why
  the cast now fails with `42846` while calling the original function still works.

## Resolve routine signatures

Write each name beside its input types and label its kind in `pg_proc`. Use `f` for a function, `p` for a procedure and
`a` for an aggregate. Predict the surviving signatures after each change. Each case starts with its own definitions.

- [CREATE FUNCTION](reference/sql-createfunction.case) doubles the shipment. Check its immutable flag `i`. Replacing the
  integer result with text raises `42P13`. [ALTER FUNCTION](reference/sql-alterfunction.case) marks a tally STRICT. Why
  does the same NULL call now skip the function body and return NULL instead of zero? A missing text overload raises
  `42883`.
- [CREATE PROCEDURE](reference/sql-createprocedure.case) defines a receiver that logs one shipment. A duplicate
  signature raises `42723`. [ALTER PROCEDURE](reference/sql-alterprocedure.case) renames a packer. What happens when the
  next name is taken by a function with the same input type (`42723`)?
  [DROP PROCEDURE](reference/sql-dropprocedure.case) removes the sender. Dropping it again fails (`42883`). Explain why
  the earlier dispatch remains visible.
- [CALL](reference/sql-call.case) returns pairs and a remainder. Pass the shipment as INOUT and NULL for the OUT
  position. Omitting the placeholder raises `42883`. Predict both outputs for five and eight units.
  [DO](reference/sql-do.case) runs a loop once per unit in an anonymous block. A second block inserts 99 then raises an
  exception (`P0001`). Use the count, maximum and sum to tell which writes survived.
- [ALTER ROUTINE](reference/sql-alterroutine.case) renames only the integer overload. Trying the old integer signature
  again raises `42883`. How can the text procedure still run under the old name?
  [DROP ROUTINE](reference/sql-droproutine.case) finds two candidates without an argument list (`42725`). Specify text
  and verify the surviving integer function.

## Trace aggregate state

- [CREATE AGGREGATE](reference/sql-createaggregate.case) starts at zero and uses integer addition to combine the state
  with each non-NULL input. Compare the total with an empty filter and a NULL-only filter. A text input would need a
  different transition function (`42883`).
- [ALTER AGGREGATE](reference/sql-alteraggregate.case) renames the integer maximum. Verify its new name, kind and
  result. Trying to rename a missing text overload raises `42883`.
- Compare [DROP AGGREGATE](reference/sql-dropaggregate.case) with [DROP FUNCTION](reference/sql-dropfunction.case).
  Predict each dependent view's value after RESTRICT fails (`2BP01`). After CASCADE, verify that both the routine and
  its view are gone.

## Follow a write through triggers and rules

For each case, draw the destination tables and fill in their rows after each write. Which changes depend on a trigger
function's return value? Which follow from rewriting the original command?

- [CREATE TRIGGER](reference/sql-createtrigger.case) adds a spare to each incoming row. Predict both RETURNING values. A
  duplicate name raises `42710`. [ALTER TRIGGER](reference/sql-altertrigger.case) renames a stamp. Explain why `TG_NAME`
  changes without editing the function and why a second rename using the old name fails (`42704`).
  [DROP TRIGGER](reference/sql-droptrigger.case) removes a function's connection to the table. The function returns NULL
  to skip a row. Which insert survives? Check that the function remains after a second drop fails (`42704`).
- [CREATE RULE](reference/sql-createrule.case) mirrors a write with DO ALSO. A duplicate rule raises `42710`.
  [ALTER RULE](reference/sql-alterrule.case) renames a DO INSTEAD rule. Check `pg_rules` and both tables after
  inserting. Why is the source empty? Reusing the old name raises `42704`. [DROP RULE](reference/sql-droprule.case)
  restores DELETE after DO INSTEAD NOTHING suppressed it. Predict the returned quantity. Dropping the rule twice raises
  `42704`.

Event triggers observe database-wide events. Use only the disposable owner session here. Each case drops its observer in
the same transaction. List the DDL tags you expect to see before checking the log.

- [CREATE EVENT TRIGGER](reference/sql-createeventtrigger.case) filters `ddl_command_end` to CREATE TABLE. Explain the
  missing ALTER TABLE entry. An unknown event raises `42601`.
- [ALTER EVENT TRIGGER](reference/sql-altereventtrigger.case) disables logging during table creation and enables it for
  the view. Both tags match the filter. Enabling the observer after cleanup raises `42704`.
- [DROP EVENT TRIGGER](reference/sql-dropeventtrigger.case) separates two table creations. Verify that the second table
  exists even though the log holds just one entry. Repeating the drop raises `42704`.

## Identify the active role

Each `sql`, `expect` or `reject` call opens a fresh connection. Track `session_user` and `current_user` inside each
call. Use `pg_roles` for attributes and `pg_has_role` for membership.

- Compare [CREATE ROLE](reference/sql-createrole.case), [CREATE USER](reference/sql-createuser.case) and
  [CREATE GROUP](reference/sql-creategroup.case). All three create roles and reject duplicate names (`42710`). Which
  defaults to LOGIN? Draw the membership arrows for the clerk and crane operator.
- [ALTER ROLE](reference/sql-alterrole.case) enables login and sets the connection limit to the shipment quantity. Check
  the limit after trying −2 (`22023`). [ALTER USER](reference/sql-alteruser.case) disables login and renames the agent.
  [ALTER GROUP](reference/sql-altergroup.case) moves membership from day to night. Both reject a missing role (`42704`).
  Does dropping membership remove the day loader?
- [DROP ROLE](reference/sql-droprole.case) fails while the lead owns a log (`2BP01`). Transfer the log and try again.
  Compare [DROP USER](reference/sql-dropuser.case) and [DROP GROUP](reference/sql-dropgroup.case). Each repeated drop
  raises `42704`. Which endpoint of the membership survives in each case?
- [SET SESSION AUTHORIZATION](reference/sql-set-session-authorization.case) changes both identities in the owner
  session. An unknown role raises `22023`. [SET ROLE](reference/sql-set-role.case) starts with the clerk as session
  user. Predict both identities after switching to the assigned team. Why does the other team raise `42501`?

## Trace access to shipments

Run each read as the named non-owner. First check the table or column grant, then determine which rows a policy lets
through. Separate an empty result from a permission error.

- [GRANT](reference/sql-grant.case) allows a single column. An absent column raises `42703` and reading the whole table
  raises `42501`. [ALTER DEFAULT PRIVILEGES](reference/sql-alterdefaultprivileges.case) grants access to future tables
  created by this owner in one schema. A missing schema raises `3F000`. Why does reading the earlier table still raise
  `42501`?
- [REVOKE](reference/sql-revoke.case) removes the issuer's grant option. Draw the chain that stops RESTRICT (`2BP01`).
  After CASCADE, check the issuer's read and grant option and the recipient's rejected read (`42501`).
- [CREATE POLICY](reference/sql-createpolicy.case) uses USING for visibility and WITH CHECK for writes. Predict the
  visible dock and the outcome of inserting at dock 20 (`42501`). A duplicate name raises `42710`.
  [ALTER POLICY](reference/sql-alterpolicy.case) switches the visible berth. Adding a write check to a SELECT policy
  fails (`42601`). [DROP POLICY](reference/sql-droppolicy.case) removes the only permissive policy. Explain the zero
  count with SELECT still granted and row security enabled. Repeating the drop raises `42704`.
- [REASSIGN OWNED](reference/sql-reassign-owned.case) transfers a table and preserves its row. An unknown successor
  raises `42704`. [DROP OWNED](reference/sql-drop-owned.case) encounters a dependent report (`2BP01`). After CASCADE,
  identify the removed objects, the revoked grant on the shared table and the surviving role.

## Trace a foreign read back to its source

Each case starts with its own source in the disposable database. The [runner](reference.sh) installs postgres_fdw.
`foreign_source` commits five or eight units and creates a server pointing to the cluster's private Unix socket.
`foreign_link` adds a user mapping and a foreign table. A second connection reads the source, so it needs the first
connection's setup to commit. Draw the dependencies before predicting each failure.

- [CREATE FOREIGN DATA WRAPPER](reference/sql-createforeigndatawrapper.case) gives a new wrapper the extension's handler
  and validator. A duplicate name raises `42710`.
  [ALTER FOREIGN DATA WRAPPER](reference/sql-alterforeigndatawrapper.case) starts with no handler. Which function serves
  the read after a missing replacement raises `42883`?
  [DROP FOREIGN DATA WRAPPER](reference/sql-dropforeigndatawrapper.case) encounters a dependent server (`2BP01`). Follow
  CASCADE through the server to its link. Where are the units still stored?
- [CREATE SERVER](reference/sql-createserver.case) supplies the socket directory and database. A second definition
  raises `42710`. [ALTER SERVER](reference/sql-alterserver.case) adds fetch_size. Why does ADD again fail (`42710`)? How
  would you change the existing option? [DROP SERVER](reference/sql-dropserver.case) needs CASCADE here (`2BP01`). Check
  the source after losing the local link.
- [CREATE USER MAPPING](reference/sql-createusermapping.case) associates the current local role with a remote login. The
  same user and server cannot have two mappings (`42710`). [ALTER USER MAPPING](reference/sql-alterusermapping.case)
  corrects the login with SET. Compare the failed ADD (`42710`) with the stored options. After
  [DROP USER MAPPING](reference/sql-dropusermapping.case), why do both a second drop and a read raise `42704` even
  though the foreign table remains?
- [CREATE FOREIGN TABLE](reference/sql-createforeigntable.case) maps quantity to units. A duplicate relation name raises
  `42P07`. Predict the source row after updating quantity. [ALTER FOREIGN TABLE](reference/sql-alterforeigntable.case)
  pins the remote column name before renaming the local one. Reusing the old local name raises `42703`.
  [DROP FOREIGN TABLE](reference/sql-dropforeigntable.case) encounters a dependent view (`2BP01`). Which two names
  disappear under CASCADE?
- [IMPORT FOREIGN SCHEMA](reference/sql-importforeignschema.case) limits the import to one table. Repeating it raises
  `42P07`. Check for the excluded notes and predict what a later source update does to the imported reading.

## Inspect logical replication definitions

These cases check catalog definitions only. They transfer no rows. The subscriptions use `connect=false` and
`slot_name=NONE` so they stay disabled, skip initial synchronization and have no associated replication slot. Use the
[logical replication drill](logical.sh) to investigate actual delivery.

- [CREATE PUBLICATION](reference/sql-createpublication.case) selects inserts only. Predict all four operation flags. A
  duplicate raises `42710`. [ALTER PUBLICATION](reference/sql-alterpublication.case) uses SET TABLE to replace the
  membership. Why does ADD TABLE now raise `42710`? [DROP PUBLICATION](reference/sql-droppublication.case) leaves the
  fare table intact. A second drop raises `42704`.
- [CREATE SUBSCRIPTION](reference/sql-createsubscription.case) records a site-specific publication name without checking
  that it exists. A duplicate subscription raises `42710`. [ALTER SUBSCRIPTION](reference/sql-altersubscription.case)
  replaces that list with `refresh=false`. Check the enabled flag and slot name. Renaming an unknown subscription raises
  `42704`. [DROP SUBSCRIPTION](reference/sql-dropsubscription.case) removes the local definition. Predict the remaining
  local returns and the result of a repeated drop (`42704`).

## Sort labels and convert their bytes

- [CREATE COLLATION](reference/sql-createcollation.case) copies the C collation. Predict the byte order of the shipment
  digit, uppercase Z and lowercase a. Reusing the name raises `42710`.
  [ALTER COLLATION](reference/sql-altercollation.case) renames a collation. Why can the column still report its
  collation when another rename using the old name raises `42704`? [DROP COLLATION](reference/sql-dropcollation.case)
  encounters a dependent column (`2BP01`). Which value survives CASCADE in the same row?
- [CREATE CONVERSION](reference/sql-createconversion.case) registers a default for LATIN1 to UTF8 in public. A second
  default for that direction in the same schema raises `42710`. The case explicitly places public before pg_catalog for
  lookup. Predict the UTF8 bytes for LATIN1 hex `e9`. [ALTER CONVERSION](reference/sql-alterconversion.case) renames a
  conversion. Verify the source and destination encodings and explain the failed rename using the old name (`42704`).
  [DROP CONVERSION](reference/sql-dropconversion.case) removes a nondefault conversion in the reverse direction. Why
  does a second drop fail (`42704`) while the built-in default still converts the bytes?

## Follow a label through text search

A parser splits input into typed tokens. A configuration maps each token type to an ordered list of dictionaries. Each
dictionary uses a template's functions to interpret its options and return lexemes. Follow `Boxes 5` through these
steps, then substitute the depot quantity. The CREATE cases also try a duplicate name in the same schema (`23505`).
Before each DROP, draw the dependencies and predict why the first attempt raises `2BP01`.

- [CREATE TEXT SEARCH PARSER](reference/sql-createtsparser.case) reuses the default parser's support functions. Match
  each nonblank token to its type in input order. After [ALTER TEXT SEARCH PARSER](reference/sql-altertsparser.case),
  the old name fails (`42704`). How many tokens does the renamed parser emit for a dock code with no space?
  [DROP TEXT SEARCH PARSER](reference/sql-droptsparser.case) uses CASCADE. Check for the configuration that selected it.
- [CREATE TEXT SEARCH TEMPLATE](reference/sql-createtstemplate.case) uses the simple dictionary's initialization and
  lexeme functions. Predict the normalized label. [ALTER TEXT SEARCH TEMPLATE](reference/sql-altertstemplate.case)
  changes the name. Why does the existing dictionary still work after the old name stops resolving (`42704`)?
  [DROP TEXT SEARCH TEMPLATE](reference/sql-droptstemplate.case) uses CASCADE. Check for the dependent dictionary.
- [CREATE TEXT SEARCH DICTIONARY](reference/sql-createtsdictionary.case) filters English stop words and lowercases other
  words. Compare `The` and `Boxes` after [ALTER TEXT SEARCH DICTIONARY](reference/sql-altertsdictionary.case) sets
  ACCEPT to false. An empty array discards a stop word. NULL lets another dictionary try the token. What remains in
  effect after an unknown option raises `22023`? [DROP TEXT SEARCH DICTIONARY](reference/sql-droptsdictionary.case)
  follows the dependency through the mapping. Does its configuration survive CASCADE?
- [CREATE TEXT SEARCH CONFIGURATION](reference/sql-createtsconfig.case) copies simple. Compare searches for `boxes` and
  `box`. [ALTER TEXT SEARCH CONFIGURATION](reference/sql-altertsconfig.case) sends ASCII words to the English stemmer.
  Predict the lexemes and their positions. Why does ADD for the same word mapping raise `23505`?
  [DROP TEXT SEARCH CONFIGURATION](reference/sql-droptsconfig.case) removes a copy and its dependent view with CASCADE.
  Verify that the original simple configuration still works.

## Measure loads and rebuild storage

Use 5 for the harbour shipment and 8 for the depot. For each case, predict the evidence you can still read after the
rejected statement.

- [CREATE STATISTICS](reference/sql-createstatistics.case) registers a joint distinct count for dock and lane. A
  duplicate name raises `42710`. Look at the definition and its missing sample before ANALYZE. Each dock appears with
  exactly one lane. How many distinct pairs should the sample show?
  [ALTER STATISTICS](reference/sql-alterstatistics.case) sets a target for another pair. Which target remains after an
  attempt to change an unknown object (`42704`)? [DROP STATISTICS](reference/sql-dropstatistics.case) removes the
  definition. A repeated drop raises `42704`. Predict the bay value left in the table.
- [ANALYZE](reference/sql-analyze.case) requests just the units column. An unknown column raises `42703`. Predict the
  rows in pg_stats and the most common value when all ten loads have the same quantity.
  [VACUUM](reference/sql-vacuum.case) fails in a transaction block (`25001`). After running it separately, compare the
  live row estimate in pg_class with the surviving load. Larger tables can have approximate estimates.
- [CLUSTER](reference/sql-cluster.case) needs an index on the first run (`42704`). Compare insertion order with tuple
  locations after the rewrite. Explain why a report still needs ORDER BY. [REINDEX](reference/sql-reindex.case) rejects
  a table passed as an index (`42809`). Compare the index file number before and after the rebuild, then check validity
  and the original row.
- [CHECKPOINT](reference/sql-checkpoint.case) rejects an unprivileged observer (`42501`). After a logged write and a
  checkpoint by the cluster owner, compare the checkpoint WAL positions. Why compare positions instead of predicting a
  fixed byte offset?

## Manage a disposable cluster

Keep these changes in the runner's temporary cluster. Each case creates its own resources. Trace which commands need a
fresh connection and which operate on a shared catalog.

- [CREATE DATABASE](reference/sql-createdatabase.case) copies template0. A repeated name raises `42P04`. Connect to the
  copy and check its connection limit. [ALTER DATABASE](reference/sql-alterdatabase.case) sets work_mem for new
  connections to the routing database. Predict the value on login and explain why renaming an absent database fails
  (`3D000`). [DROP DATABASE](reference/sql-dropdatabase.case) fails when connected to the target (`55006`). Which
  database can you use to finish the drop and verify the catalog?
- [CREATE TABLESPACE](reference/sql-createtablespace.case) points to an empty directory outside the data directory.
  Reusing the name raises `42710`. Trace a table to its path through pg_class and pg_tablespace.
  [ALTER TABLESPACE](reference/sql-altertablespace.case) sets random_page_cost. Which option survives an unknown setting
  (`22023`)? [DROP TABLESPACE](reference/sql-droptablespace.case) encounters a table (`55000`). Move it to pg_default,
  remove the empty tablespace and check the row before the cluster disappears.
- [ALTER SYSTEM](reference/sql-altersystem.case) writes a lock timeout to postgresql.auto.conf. A reset in a transaction
  block fails (`25001`). Read the file through pg_file_settings, then verify the separate reset removed the entry. This
  case skips reload. Why would a file entry alone be insufficient evidence of a live timeout?
- [ALTER LARGE OBJECT](reference/sql-alterlargeobject.case) transfers a label stored as bytes. An unknown owner raises
  `42704`. Switch to the new owner and decode the bytes before the runner unlinks the object and drops the role.

## Extend the disposable database

Use only the libraries in the pinned images and the verified regression module from setup. The runner has superuser
privileges in a temporary cluster. Before each drop, list the objects that will disappear and predict which rows will
still be readable.

- [CREATE EXTENSION](reference/sql-createextension.case) installs hstore. Extract the shipment quantity by key after the
  duplicate install fails (`42710`). [ALTER EXTENSION](reference/sql-alterextension.case) moves citext to labels. A
  second move to a missing schema fails (`3F000`). Why qualify both the type and equality operator when comparing the
  two box labels? [DROP EXTENSION](reference/sql-dropextension.case) encounters a column of type ltree (`2BP01`).
  Inspect the entire row after CASCADE.
- [LOAD](reference/sql-load.case) tries an absent module (`58P01`), then loads auto_explain. Compare the setting before
  loading, after setting a threshold in milliseconds and on a fresh connection. Which session can see the module's
  settings? How does this differ from installing hstore in the database?
- [SECURITY LABEL](reference/sql-security-label.case) marks the manifest `classified` using provider `dummy`. Predict
  the row in `pg_seclabel` after the provider rejects `fragile` (`42602`). Why can a fresh session read that row without
  loading the module? Clear the label with `IS NULL` and check that the shipment survives.
- [CREATE LANGUAGE](reference/sql-createlanguage.case) gives the PL/pgSQL call handler another language name. A
  duplicate raises `42710`. Predict the result of doubling the shipment.
  [ALTER LANGUAGE](reference/sql-alterlanguage.case) renames a language after creating a function. The old name fails
  (`42704`). Follow the function's language OID and call the function. [DROP LANGUAGE](reference/sql-droplanguage.case)
  encounters a dependent function (`2BP01`). Check whether you can still resolve the function after CASCADE.
- [CREATE TRANSFORM](reference/sql-createtransform.case) registers a TO SQL function for an integer and a language.
  These cases check registration only. PL/pgSQL does not invoke transforms. The binary receive function has the required
  signature and serves only as a catalog example. Why does replacing it with int4abs fail (`42P17`)? Check the original
  entry in pg_transform. [DROP TRANSFORM](reference/sql-droptransform.case) removes a bigint registration. A second drop
  fails (`42704`). Can you still find the language?

## Trace operators and storage

- [CREATE OPERATOR](reference/sql-createoperator.case) binds a symbol to integer addition. Predict the sum and explain
  why repeating the same signature raises `42723`. [ALTER OPERATOR](reference/sql-alteroperator.case) moves an integer
  multiplication operator. Why does a text right operand fail to identify it (`42883`)? Call it with a schema qualifier.
  [DROP OPERATOR](reference/sql-dropoperator.case) encounters a dependent view (`2BP01`). After CASCADE, check the view,
  the custom subtraction operator and ordinary subtraction.
- [CREATE OPERATOR FAMILY](reference/sql-createopfamily.case) creates an empty hash family. A duplicate raises `42710`.
  Count its strategies. [ALTER OPERATOR FAMILY](reference/sql-alteropfamily.case) adds equality as strategy 1 and
  hashint4 as support function 1. Explain why both can use 1 and why adding equality again fails (`42710`).
  [DROP OPERATOR FAMILY](reference/sql-dropopfamily.case) encounters an index through a member class (`2BP01`). Trace
  the cascade from family to class to index.
- [CREATE OPERATOR CLASS](reference/sql-createopclass.case) pairs integer equality with hashing. A duplicate raises
  `42710`. Find the class selected by the index and check index validity. Does a matching row alone prove that the
  planner used the index? [ALTER OPERATOR CLASS](reference/sql-alteropclass.case) changes the class name. The old name
  fails (`42704`). Compare the names of the class and its automatically created family through pg_index.
  [DROP OPERATOR CLASS](reference/sql-dropopclass.case) encounters an index (`2BP01`). Which table row survives CASCADE?
- [CREATE ACCESS METHOD](reference/sql-create-access-method.case) registers another name for the heap table handler. A
  duplicate raises `42710`. Trace the stored row to its table's method through pg_class and pg_am.
  [DROP ACCESS METHOD](reference/sql-drop-access-method.case) encounters a table (`2BP01`). Move it to heap, drop the
  unused method and verify both the row and the catalog change.

## Depot practice

Close the example. Write `depot-reference.sql` for the same contract with loads
`(1,10,5),(2,10,8),(3,30,4),(4,NULL,7),(5,30,4)`. Predict the output and submit on both releases.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh reference "$pin" depot depot-reference.sql
done
```

Save the release, site, input rows, predictions, SQL, commands and output. Reverse the tie-breaker and explain the
difference between expected and received rows. Fix it and rerun. Each run uses a fresh cluster. Record cleanup by
checking that `docker ps -a --filter name=NAME` shows no container for the printed name after success and failure. A
reviewer should check why the query keeps empty docks and resolves ties consistently on new data. Scripted results alone
grant no learner pass.
