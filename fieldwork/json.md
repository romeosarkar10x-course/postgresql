# Correct a shipment

Predict which harbour shipments contain a line for two units of tea. What if the SKU and quantity occur on different
lines? Which notes disappear when extracted as text? Predict which GIN index can answer a top-level key test.

## Harbour walkthrough

The [runner](json.sh) loads each shipment as received JSON (`raw`) and as editable JSONB (`doc`). The relational copy
uses `headers(id,has_note,note)` and `items(id,pos,sku,units)`. Positions start at one. Another 3,000 single-line
shipments carry different box codes and no notes.

| id  | items in order | note               |
| --- | -------------- | ------------------ |
| 1   | salt 1, tea 2  | absent             |
| 2   | tea 1, salt 2  | JSON null          |
| 3   | tea 2          | the string "null"  |
| 4   | salt 1, salt 1 | the word "fragile" |
| 5   | empty          | absent             |

Keep the source rows intact. Require an array at `doc.items`, allowing empty arrays. Return one row per line in
`unpacked(id,pos,sku,units,state,note)` with the note state `absent`, `null` or `value` and its text when present.
Implement `revise(document,position,new_units)` for existing lines, preserving all other fields. Use trusted SQL only.
Cache the images once, then run from the repository root.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-json.sql << 'SQL'
ALTER TABLE shipments ADD CHECK ((jsonb_typeof(doc->'items')='array') IS TRUE);
CREATE VIEW unpacked AS
SELECT id,pos,sku,units,
       CASE WHEN NOT (doc ? 'note') THEN 'absent'
            WHEN doc->'note'='null'::jsonb THEN 'null' ELSE 'value' END AS state,
       doc->>'note' AS note
FROM shipments, JSON_TABLE(doc,'$.items[*]' COLUMNS (
    pos FOR ORDINALITY, sku text PATH '$.sku', units integer PATH '$.units'
)) AS line;
CREATE FUNCTION revise(jsonb,int,int) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
    SELECT jsonb_set($1,ARRAY['items',($2-1)::text,'units'],to_jsonb($3),false)
$$;
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh json "$pin" harbour harbour-json.sql
done
```

## Read the evidence

The duplicate SKU example keeps whitespace and both keys in `json`. Converting to `jsonb` keeps only the last value.
Check `IS JSON WITH UNIQUE KEYS` on incoming text before conversion if duplicate keys are errors. Keep the raw input for
replay and use JSONB when frequent filtering justifies parsing on write.

Try dropping `IS TRUE` from the constraint. A missing array makes the comparison unknown, which a CHECK accepts. The
runner expects SQLSTATE 23514 for missing, null, object and string values. This rule protects the array shape only. The
relational design also enforces a positive quantity and a unique position within each shipment. Updating one line there
locks that line. Changing one element in JSONB writes a new version of the shipment row and competing edits to other
lines must wait for the row lock.

The key test `?` finds a note even when it contains JSON null. Extraction with `->` preserves JSON null, while `->>`
returns SQL NULL for both absent and JSON null. Row 3 contains four characters of text. JSON_TABLE emits one row per
array element. Row 4 must retain both positions and row 5 emits no lines. The runner compares all values and duplicate
counts against a join using `EXCEPT ALL` in both directions.

## Find tea twice

Compare these predicates on the same snapshot. The runner builds each GIN index separately, executes both predicates and
checks the ordered IDs against the relational query.

```sql
SELECT DISTINCT id FROM items WHERE sku='tea' AND units=2 ORDER BY id;
SELECT id FROM shipments WHERE doc @> '{"items":[{"sku":"tea","units":2}]}' ORDER BY id;
SELECT id FROM shipments WHERE doc @? '$.items[*] ? (@.sku == "tea" && @.units == 2)' ORDER BY id;
```

Both JSON predicates require one item to satisfy both tests. The path visits every element and applies the filter to
that element (`@`). Two independent containment tests could match the tea and salt lines of row 2 separately. Expect IDs
1 and 3. Now change the second line of shipment 1 to one unit and the first line of shipment 2 to two units. JSON_TABLE
starts counting at one, while a JSON array path starts at zero. The new hits should be 2 and 3. Compare the line reports
for accidental changes to siblings, note states or duplicate lines.

Compare the printed index conditions, main-fork bytes and rows removed by recheck. The runner discourages sequential
scans to expose available paths and rebuilds each index on each snapshot. These plans demonstrate operator support. They
do not predict production latency. `jsonb_ops` indexes individual keys and values and supports `doc ? 'note'`.
`jsonb_path_ops` combines the path and value in each hash, so it can narrow a value search but lacks standalone keys for
the existence test. Even matching path and value pairs can belong to different array elements. PostgreSQL rechecks the
heap document.

## Depot practice

Close the walkthrough and build `depot-json.sql` from the contract above. Replace tea with rice and each two-unit
quantity with seven units in the fixture and corrections. Predict the matching IDs and note states in both snapshots.
Reproduce a failed submission and repair it. Expect additional documents during verification.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh json "$pin" depot depot-json.sql
done
```

Save release, site, commands, SQL, predictions, failure and repair, both line reports, index conditions, sizes and
rechecks. Record the container name and verify that `docker ps -aq --filter "name=^/NAME$"` prints nothing after
substituting that name. Rerun to reset. Explain the missing-key failure and one false candidate. Recommend storage and
an index for a desk that frequently edits individual lines and looks for notes. Support the choice with the measured
plans, storage and the constraints each design enforces.
