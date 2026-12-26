# When can dispatch trust an alert?

Predict the raw and stored quantities for a two-row insert. If the writer updates both jobs and rolls back, which
receipts survive? When can a connected listener first see an alert? What if the listener itself has an open transaction?

## Harbour walkthrough

Supply trusted SQL to the [runner](triggers.sh). It runs as the disposable cluster owner with superuser rights for event
triggers. The six tables start empty. All columns are integers except the two text fields in ddl.

- Keep the original INSERT into `jobs(id PRIMARY KEY, units NOT NULL)` and add a rewrite action to log the input in
  `requests(id,units)`. Use separate BEFORE ROW triggers to double units and then add one.
- After each insert record `copies(id,depth)` with the current trigger depth. For each positive ID insert one companion
  job with the opposite ID and zero input units. Include the companions in all three tables.
- For each UPDATE write `batches(n,prior,final)` with the affected row count and both sums from transition tables. Use
  zeros for an empty set. Notify channel dispatch with the count as decimal text. Record each updated row in
  `settled(id,units)` at commit with a deferred constraint trigger.
- For CREATE TABLE only, log the command tag and qualified table identity in `ddl(tag,obj)` at DDL command end.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-triggers.sql << 'SQL'
CREATE RULE capture AS ON INSERT TO jobs DO ALSO
    INSERT INTO requests VALUES(NEW.id, NEW.units);

CREATE FUNCTION adjust() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.units := NEW.units * TG_ARGV[0]::int + TG_ARGV[1]::int;
    RETURN NEW;
END $$;
CREATE TRIGGER z_add BEFORE INSERT ON jobs FOR EACH ROW EXECUTE FUNCTION adjust(1,1);
CREATE TRIGGER a_double BEFORE INSERT ON jobs FOR EACH ROW EXECUTE FUNCTION adjust(2,0);

CREATE FUNCTION companion() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO copies VALUES(NEW.id, pg_trigger_depth());
    IF NEW.id > 0 THEN
        INSERT INTO jobs VALUES(-NEW.id, 0);
    END IF;
    RETURN NULL;
END $$;
CREATE TRIGGER mirror AFTER INSERT ON jobs FOR EACH ROW EXECUTE FUNCTION companion();

CREATE FUNCTION summarize() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE total int;
BEGIN
    SELECT count(*) INTO total FROM changed;
    INSERT INTO batches VALUES(total, (SELECT coalesce(sum(units),0) FROM original),
                                      (SELECT coalesce(sum(units),0) FROM changed));
    PERFORM pg_notify('dispatch',total::text);
    RETURN NULL;
END $$;
CREATE TRIGGER report AFTER UPDATE ON jobs REFERENCING OLD TABLE AS original NEW TABLE AS changed
    FOR EACH STATEMENT EXECUTE FUNCTION summarize();

CREATE FUNCTION receipt() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO settled VALUES(NEW.id,NEW.units);
    RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER close_job AFTER UPDATE ON jobs DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION receipt();

CREATE FUNCTION creation() RETURNS event_trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO ddl SELECT TG_TAG,object_identity FROM pg_event_trigger_ddl_commands()
        WHERE object_type='table';
END $$;
CREATE EVENT TRIGGER remember ON ddl_command_end WHEN TAG IN ('CREATE TABLE')
    EXECUTE FUNCTION creation();
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh triggers "$pin" harbour harbour-triggers.sql
done
```

## Reconcile the trace

1. Read both INSERT plans from EXPLAIN. The rewriter adds a second query using the original input expressions. The
   INSERT rule sees 2 and 5 even though the executor stores 5 and 11. Avoid volatile input expressions here. A rewrite
   can evaluate an expression more than once. Use a row trigger when the receipt must describe the actual stored row.
2. Same-kind triggers for the same event fire in name order. The row returned by `a_double` becomes the input of
   `z_add`, even though the lab creates the latter first. Rename `z_add` to `a_add` and rerun. Predict the failure on
   both the originals and the companions. Check the `structure` counts for two enabled BEFORE INSERT row triggers, one
   AFTER UPDATE statement trigger with both transition tables and one initially deferred UPDATE row trigger.
3. AFTER INSERT sees each completed row. Following the nested INSERT takes depth from one to two. The sign check ends
   recursion, and each companion goes through the rule and both adjustments again. Match by ID. Row processing order
   within a batch is unspecified. The return value of the AFTER trigger is ignored.
4. The database-wide event trigger sees a table name after creation while the transaction can still fail. Compare
   `tentative` with `ddl`. Rolling back removes the abandoned table and its audit row. The subsequent ALTER TABLE
   succeeds without adding another CREATE event.
5. Rolling back LISTEN leaves no channel. After registration commits, the writer adds each positive ID to its job's
   units. The statement trigger gets all old rows and all new rows as two relations. Compare their sums independently.
   In `pending 1|0` the writer sees one summary and zero deferred receipts. The listener sees zero summaries. Rollback
   leaves no alert, summary, unit change or receipt. Repeating the update and committing fires the deferred checks and
   delivers `alert=2`. Verify two receipts, a total of 16 before and 19 after.
6. The listener opens a transaction. A separate UPDATE matches zero rows, so the statement trigger still runs once. At
   Read Committed the listener sees two summaries in its next query, yet receives `alert=0` only when its own
   transaction ends. The runner reads each psql reply through a marker before advancing the other session.
7. Disconnect loses the subscription. While offline the first job gains four units. Reconnect, check for no channels,
   commit LISTEN and then take a fresh snapshot. Find the missed update in the durable batch and receipt records. No old
   alert replays. Two identical NOTIFY commands in one transaction produce one `alert=live`. Treat alerts as a prompt to
   reread durable state. Handle overlap between initial reads and new notifications idempotently.

## Depot practice

Close the walkthrough. Implement the six-table contract from scratch in `depot-triggers.sql`. Jobs 1 and 2 start with
inputs 7 and 3. Predict the raw and adjusted rows, batch totals, receipts and client output at every boundary. Expect
checks for changed values, empty updates, trigger definitions and missed deliveries.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh triggers "$pin" depot depot-triggers.sql
done
```

Save the release, site, commands, SQL and predictions alongside failed and corrected transcripts. Explain each
difference between requested and stored values, justify the recursion boundary, and match tentative and committed writes
to each query reply and alert. Explain how a consumer recovers after a missed event. Record the container name,
substitute it in `docker ps -aq --filter "name=^/NAME$"` and save the empty result. Rerun for a fresh cluster.
