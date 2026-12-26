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
Rejected expressions show the SQLSTATE. These examples sample each section from 9.1 through 9.9 on both releases.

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
