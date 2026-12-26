# How many units fit in each crate?

A warehouse prints a two-digit code on each batch. Keep labels consisting of exactly one uppercase ASCII letter, a
hyphen and two ASCII digits. Preserve leading zeros. Divide units by crates, truncating toward zero even for returns.
Keep valid labels when units or crates are missing or crates is zero, with a NULL share.

## Predict first

For each expression record the value and PostgreSQL type, or the five-character SQLSTATE. Distinguish empty strings,
empty scalar subqueries and SQL NULL. Run each expression separately when checking errors.

```sql
SELECT NOT (SELECT true WHERE false);
SELECT ''::text IS DISTINCT FROM NULL;
SELECT -5 / 2;
SELECT 5 / 0;
SELECT 'A'::text || NULL::text;
SELECT get_byte(decode('00ff', 'hex'), 1);
SELECT B'1' & B'01';
SELECT 'A-09x' ~ '^[A-Z]-[0-9]{2}$';
SELECT to_char(100, 'FM00');
SELECT date '2024-03-01' - date '2024-02-28';
```

In a scratch database, predict how declaration order, inclusive bounds and empty inputs affect these results. For the
UUID, predict whether the pattern matches. The digits vary on each call.

```sql
CREATE TYPE stage AS ENUM ('queued', 'boxed', 'sent');
SELECT enum_first(NULL::stage);
SELECT enum_range('sent'::stage, 'boxed'::stage);
SELECT point(2,2) <@ box(point(0,0), point(2,2));
SELECT broadcast(inet '192.0.2.4/31');
SELECT to_tsvector('simple', 'boxes') @@ to_tsquery('simple', 'box:*');
SELECT gen_random_uuid()::text ~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab]';
SELECT xmlparse(DOCUMENT '<box/><box/>');
SELECT '[0,null]'::jsonb -> -1;
SELECT '[0,null]'::jsonb ->> -1;
SELECT nullif(1, 1.0);
SELECT array_position('[0:1]={NULL,5}'::int[], NULL);
SELECT '{[1,5)}'::int4multirange - '{[2,4)}'::int4multirange;
SELECT int4range(1,5) - int4range(2,4);
```

Run the following statements in order with autocommit enabled. Predict which ticket survives rollback and when the
sequence runs out.

```sql
CREATE SEQUENCE ticket MAXVALUE 2;

BEGIN;

SELECT
    nextval ('ticket');

ROLLBACK;

SELECT
    nextval ('ticket');

SELECT
    nextval ('ticket');
```

Before running the lab, predict which expressions yield a NULL, a default, a count or an error. For the series, list the
rows in generation order. Run the settings examples in their own transactions in the scratch database.

```sql
SELECT sum(1), count(*) WHERE false;
SELECT percentile_disc(1) WITHIN GROUP (ORDER BY x) FROM (VALUES (4),(2),(NULL)) t(x);
SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY x) FROM (VALUES (4),(2)) t(x);
SELECT lag(NULL::int, 0, 7) OVER (), lag(5, 1, 7) OVER ();
SELECT ntile(0) OVER ();
SELECT NULL::int = ALL (SELECT 1 WHERE false);
SELECT 1 NOT IN (SELECT NULL::int);
SELECT ROW(0,NULL::int) < ROW(1,2), ROW(1,NULL::int) < ROW(1,2);
SELECT 1 = ANY (ARRAY[]::int[]);
SELECT * FROM generate_series(3,1,-1);
SELECT * FROM generate_series(1,3,0);
SELECT pg_input_is_valid('32768','smallint');
SELECT current_setting('lab.missing', true);
SELECT set_config('statement_timeout','-1',true);
```

Four cases need the runner's scratch objects. Predict their results before reading the cases.

- MERGE uses array positions as delivery IDs. Starting with an empty target, submit arrays containing one NULL, no
  elements, one positive quantity and then zero. A match updates the quantity or deletes on zero. A new ID inserts.
  Which actions does RETURNING report at each step? Can you call merge_action in an ordinary SELECT?
- A row trigger builds a search vector using the simple configuration. Compare NULL, empty text and `Box box`. How many
  distinct lexemes and positions survive?
- A DDL event trigger records the schema of each command. Compare creating a schema, creating a table in it and
  repeating the table creation with IF NOT EXISTS. Which command gives a NULL schema and which adds no log entry?
- ANALYZE an empty table, then repeat after inserting 50 copies each of `(1,NULL)` and `(2,2)`. What frequency and
  second value should the multivariate statistics report for the pair with a NULL flag?

## Which signature wins?

Use a fresh scratch database. Predict the type even for an empty result or a NULL. Run each statement separately. For an
error, decide whether PostgreSQL failed to choose a signature or failed to convert a value.

```sql
SELECT 1 + NULL;
SELECT '' || '';
SELECT 1 + '2';
SELECT '1' + '2';
SELECT 1 + 'two';
SELECT date '2024-02-28' + 1;
SELECT date '2024-02-28' + interval '1 day';
SELECT round(NULL);
SELECT round((SELECT 1::numeric WHERE false));
SELECT round(2.5::numeric);
SELECT round(2::double precision);
SELECT round(12, 1);
SELECT round(12::double precision, 1);
```

Can a value that fits a column also be passed directly to a function expecting that column's type? Compare the stored
value with the argument to factorial. Then try text containing a valid integer and text containing a word.

```sql
CREATE TABLE portions(id int, amount bigint);
INSERT INTO portions VALUES (1,NULL),(2,2.6);
SELECT amount FROM portions WHERE id=2;
SELECT factorial(3);
SELECT factorial(2.6);
SELECT factorial(2.6::bigint);
SELECT factorial('3'::text);
SELECT factorial('3'::text::bigint);
SELECT factorial('three'::text::bigint);
```

These functions have the same body. Predict the array type from the declarations. For UNION, mark the type after
combining the first two SELECTs. For CASE, consider whether an arm that never runs can affect the result.

```sql
CREATE FUNCTION pair_exact(anyelement, anyelement) RETURNS anyarray
    LANGUAGE sql AS $$ SELECT ARRAY[$1,$2] $$;
CREATE FUNCTION pair_wide(anycompatible, anycompatible) RETURNS anycompatiblearray
    LANGUAGE sql AS $$ SELECT ARRAY[$1,$2] $$;
SELECT pair_exact(1,NULL);
SELECT pair_exact(NULL,NULL);
SELECT pair_exact(1,2);
SELECT pair_exact(1,2.5);
SELECT pair_wide('','');
SELECT pair_wide(1,2.5);
SELECT NULL UNION SELECT NULL;
SELECT NULL UNION SELECT NULL UNION SELECT 1;
SELECT NULL::integer UNION SELECT NULL UNION SELECT 1 ORDER BY 1 LIMIT 1;
SELECT CASE WHEN true THEN '' ELSE NULL END;
SELECT CASE WHEN true THEN 1 ELSE 2.5 END;
SELECT CASE WHEN true THEN 1 ELSE 'bad' END;
```

## Harbour walkthrough

The runner loads `batches(id integer PRIMARY KEY, label text, units integer, crates integer)` with `(1,'A-07',5,2)`,
`(2,'B-00',4,0)`, `(3,'',9,3)` and `(4,NULL,3,2)`. Create a view called `packing` with exactly
`id integer, code text, share integer`. Predict the two output rows. From the repository root, cache both images. Submit
only trusted psql scripts. They run as owner inside a disposable cluster without network access.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-functions.sql << 'SQL'
CREATE VIEW packing AS
SELECT id, right(label, 2) AS code, units / NULLIF(crates, 0) AS share
FROM batches
WHERE label ~ '^[A-Z]-[0-9]{2}$';
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh functions "$pin" harbour harbour-functions.sql
done
```

Expect `1|07|2` and `2|00|NULL`. The anchors require a full match in the lab's C locale. A missing label yields unknown
and fails the filter. NULLIF turns a zero divisor into SQL NULL, so the row survives without a division error. The
runner changes the base rows and reads the view again. Each invocation starts fresh and removes its container.

## Read the results

Each case shows an input category, expression, `pg_typeof` result and JSON-rendered value or uppercase SQL NULL.
Rejected expressions show the SQLSTATE. These examples sample each section from 9.1 through 9.31 on both releases.

- [Logic](functions/functions-logical.case) treats an empty scalar subquery as NULL. NOT leaves it unknown. False
  decides AND and true decides OR even with a missing operand. Boolean input rejects `maybe` with `22P02`.
- [Comparison](functions/functions-comparison.case) distinguishes empty text from NULL. Two NULLs compare as unknown
  with equality but give false with IS DISTINCT FROM. BETWEEN includes both endpoints.
- [Math](functions/functions-math.case) gives integer −2 for −5 divided by 2. Numeric rounding of −2.5 gives −3. Integer
  division by zero raises `22012`.
- [Strings](functions/functions-string.case) propagate NULL through text concatenation with `||`. The concat function
  skips NULL arguments. Left and right count characters, so one character can contain multiple UTF-8 bytes.
- [Binary strings](functions/functions-binarystring.case) count bytes from offset zero. Offset one selects 255 in hex
  00ff. An odd number of hex digits raises `22023`.
- [Bit strings](functions/functions-bitstring.case) retain their width on a left shift. Shifting by the full width
  leaves zeros. Bitwise AND requires equal lengths and otherwise raises `22026`.
- [Matching](functions/functions-matching.case) lets % match zero characters with LIKE. SIMILAR TO matches the entire
  string. A POSIX pattern needs anchors here to reject trailing text. An unmatched bracket raises `2201B`.
- [Formatting](functions/functions-formatting.case) uses hash marks for digits that cannot fit the picture. The
  two-digit picture gives `##` for 100. Parsing February 29 in 2023 raises `22008`.
- [Dates and times](functions/functions-datetime.case) return a date when adding an integer day count to a date.
  Subtracting two dates returns integer days, here two across leap day. An unknown truncation unit raises `22023`.
- [Enums](functions/functions-enum.case) use declaration order. A typed NULL tells enum_first which type to inspect,
  yielding the stage `queued`. Reversed bounds produce an empty stage array. A NULL upper bound includes the last label.
- [Geometry](functions/functions-geometry.case) includes the corner in the box, so containment is true. A point from an
  empty scalar subquery gives a NULL distance of type double precision.
- [Networks](functions/functions-net.case) set all host bits for broadcast. One host bit gives the inet value
  `192.0.2.5/31`. A 33-bit IPv4 mask raises `22023`.
- [Text search](functions/functions-textsearch.case) matches the prefix `box` in `boxes` with the simple configuration.
  An empty plain query has zero nodes. A dangling AND operator raises `42601`.
- [UUIDs](functions/functions-uuid.case) generated by gen_random_uuid have version 4 and variant bits 10. The third
  group starts with 4 and the fourth with 8, 9, a or b, so the pattern returns true.
- [XML](functions/functions-xml.case) permits empty content. A document needs one root, so two roots raise `2200M`.
- [JSON](functions/functions-json.case) indexes from the end with −1. The last element is JSON `null` of type jsonb.
  Text extraction gives SQL NULL, as does indexing past an empty array.
- [Sequences](functions/functions-sequence.case) consume bigint 1 even when the transaction rolls back. The next call
  returns bigint 2. Another call exceeds the noncycling sequence's maximum and raises `2200H`.
- [Conditional expressions](functions/functions-conditional.case) keep empty text in COALESCE. NULLIF compares 1 with
  1.0 as numeric values, so the equal pair yields a numeric NULL.
- [Arrays](functions/functions-array.case) can start at zero. array_position finds NULL at integer subscript 0 here. An
  empty array has cardinality zero while a NULL array has NULL cardinality.
- [Ranges](functions/functions-range.case) exclude the upper endpoint by default. Removing the middle leaves two pieces,
  `{[1,2),[4,5)}` of type int4multirange. A single range cannot hold both pieces and subtraction raises `22000`.
- [Aggregates](functions/functions-aggregate.case) give a bigint NULL for sum over no integers and a bigint zero for
  count over no rows. The discrete percentile at 1 takes the largest non-NULL integer, 4. The continuous median
  interpolates to 3 of type double precision. A fraction above 1 raises `22003`.
- [Windows](functions/functions-window.case) return a stored NULL at offset zero. On the first row, lag at offset one
  uses the integer default 7. An empty frame gives first_value no row to read. Zero buckets raise `22014`.
- [MERGE](functions/functions-merge-support.case) returns text `INSERT` even for a NULL quantity. Empty input emits zero
  actions. The same ID then yields `UPDATE` and `DELETE`. Outside MERGE RETURNING, merge_action raises `42601`.
- [Subqueries](functions/functions-subquery.case) give true for ALL over zero rows even with a NULL left operand. NOT IN
  against one NULL yields unknown. A scalar subquery returning two rows raises `21000`.
- [Row and array comparisons](functions/functions-comparisons.case) give true once 0 sorts before 1. Equal first fields
  require comparing the next pair, where NULL makes the result unknown. ANY over an empty array gives false.
- [Set-returning functions](functions/functions-srf.case) produce integers 3, 2, 1 with step −1, including the stop. A
  NULL endpoint or a step in the wrong direction yields no rows. Zero step raises `22023`.
- [System information](functions/functions-info.case) distinguishes a valid smallint maximum of 32767 from 32768. The
  latter fails validation with boolean false. An unknown type raises `42704`.
- [Administration](functions/functions-admin.case) returns a text NULL for a missing setting with missing_ok enabled. An
  empty application name stays empty. A transaction-local timeout of zero disables the timer and −1 raises `22023`.
- [Row triggers](functions/functions-trigger.case) build empty tsvectors from both NULL and empty text. The repeated
  word produces one lexeme at positions 1 and 2. Calling the trigger function directly raises `XX000` on both pins.
- [Event triggers](functions/functions-event-triggers.case) log one NULL namespace for CREATE SCHEMA and `shipping` for
  CREATE TABLE. Skipping an existing table emits no command record. Reading commands outside the event raises `39P03`.
- [Statistics](functions/functions-statistics.case) expose no most-common-value items on the fresh empty table. After
  ANALYZE on 100 rows, the second NULL flag identifies a text NULL with joint frequency 0.5 of type double precision.
  Direct input of a fabricated pg_mcv_list raises `0A000`.

### Explain the conversions

- [Operators](functions/typeconv-oper.case) use the known integer in `1 + '2'` to find integer addition, yielding 3. The
  same choice makes `'two'` fail integer input with `22P02`. With two unknowns, addition is ambiguous (`42725`).
  Concatenation favors strings and gives empty text. Adding integer days to a date gives a date, while adding an
  interval gives a timestamp without time zone at midnight.
- [Functions](functions/typeconv-func.case) match a typed numeric or double precision argument to the corresponding
  one-argument round. For untyped NULL the preferred numeric-category type, double precision, wins. Two-argument round
  takes numeric and integer. The integer 12 converts implicitly to numeric, yielding 12.0. A double precision first
  argument needs a cast here or lookup fails with `42883`.
- [Storage](functions/typeconv-query.case) accepts an assignment cast from numeric to bigint, rounding 2.6 to 3. Integer
  3 widens implicitly for factorial(bigint). Neither numeric 2.6 nor typed text `'3'` converts implicitly in that call
  (`42883`). Casting each explicitly to bigint gives numeric 6 from factorial. Casting `'three'` fails before the call
  with `22P02`.
- [Polymorphism](functions/extend-types-polymorphic.case) lets one integer determine the type of an unknown NULL in
  pair_exact. Two unknowns leave anyelement unresolved (`42804`). Integer and numeric disagree (`42883`). The
  anycompatible arguments of pair_wide promote the pair to numeric, producing a numeric array. Two unknown empty strings
  resolve to text and give a two-element text array.
- [UNION and CASE](functions/typeconv-union-case.case) resolve all-unknown inputs to text. The first UNION thus produces
  text before it meets the integer, raising `42804`. Typing the first NULL as integer keeps both operations integer and
  sorting puts 1 before NULL. CASE considers all result arms, so the selected 1 becomes numeric when paired with 2.5. An
  unknown `'bad'` must convert to integer during analysis and raises `22P02` even in the unused arm.

## Depot practice

Close the walkthrough and write `depot-functions.sql` from the warehouse rules. Include the same view and column
contract. Predict the treatment of a return, a one-digit code, trailing text and unknown quantities. Try an answer that
rounds fractional shares or accepts a matching substring. Explain which rows expose each mistake.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh functions "$pin" depot depot-functions.sql
done
```

Save the release, site, commands, SQL, predictions, observed values and errors, both view results and cleanup evidence.
Explain how the operand types affect division and why missing labels and missing crate counts have different outcomes.
