# Which readings can we settle?

A meter sends an approximate reading alongside an exact bill amount. Keep every finite reading, including negative
values and zero. Omit missing readings, infinities and NaN. Return the amount rounded to cents twice, once as an exact
decimal and once as money.

## Predict before running

Write the result or five-character SQLSTATE for each expression. Which failures come from parsing and which from range
checks? Record what happens if you move the cast to bigint before the addition.

```sql
SELECT 2147483647::integer + 1;
SELECT '1.5'::integer;
SELECT (-1.005)::numeric(5,2), 999.994::numeric(5,2);
SELECT 999.995::numeric(5,2);
SELECT 1.01::money / 2;
SELECT 'NaN'::real = 'NaN'::real, 'NaN'::float8 > 'Infinity'::float8;
SELECT 1::float8 / 0::float8;
```

A second feed carries meter metadata. Predict the results below in the lab's UTF-8 database. For each width cast, also
predict what happens if you insert the original value directly into a column of that width. Which fields can carry a
zero byte? Which timestamps preserve an instant?

```sql
SELECT length('é'::varchar(1)), octet_length('é'::text), octet_length('é'::char(3));
SELECT 'éx'::varchar(1), B'1'::bit(3);
SELECT get_byte('\x00ff'::bytea, 2);
SELECT 'o'::boolean;
SELECT TRUE OR NULL, FALSE AND NULL, (TRUE AND NULL) IS UNKNOWN, NULL::boolean IS FALSE;
SELECT date '1900-02-29';
SELECT time(0) '23:59:59.9', timestamptz '2024-01-01 00:00+02' AT TIME ZONE 'UTC';
SELECT (date '2024-01-31' + interval '1 month')::date;
SELECT cidr '192.0.2.255/24';
SELECT point '(3,4)' <@ circle '<(0,0),5>';
SELECT XMLPARSE(DOCUMENT '<m/><n/>');
SELECT uuid '{A0EEBC999C0B4EF8BB6D6BB9BD380A11}';
```

## Harbour walkthrough

The runner creates `readings(id integer PRIMARY KEY, amount numeric, reading double precision)`. Harbour has
`(1,12.345,4)`, `(2,-1.005,0)`, `(3,7,NaN)`, `(4,5,Infinity)` and `(5,0,-Infinity)`. Create a view named `settlement`
with columns `id integer`, `rounded numeric(5,2)` and `charge money`. The checker compares every row ordered by ID,
converting money back to numeric to compare cents. It then invalidates the old readings and checks that the view follows
two fresh readings.

From the repository root, cache both amd64 images. Only submit trusted psql files. They run as the owner of a disposable
cluster without network access.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-types.sql << 'SQL'
CREATE VIEW settlement AS
SELECT id, amount::numeric(5,2) AS rounded, amount::money AS charge
FROM readings
WHERE reading > '-Infinity' AND reading < 'Infinity';
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh types "$pin" harbour harbour-types.sql
done
```

Look for `1|12.35|12.35` and `2|-1.01|-1.01`. Check each prediction against the output and read the matching case.

- [Integers](types/datatype-int.case) use signed 16, 32 or 64 bits. Adding one to the largest integer fails with `22003`
  before an outer cast can help. Widen an operand first to get 2147483648. Fractional text fails integer input with
  `22P02`.
- [Decimal](types/datatype-numeric-decimal.case) rounds ties away from zero before checking precision. With five digits
  including two fractional places, 999.994 fits as 999.99. The next thousandth rounds to 1000.00 and fails with `22003`.
  Negative scale rounds left of the decimal point. Scale greater than precision requires leading fractional zeros.
  Unconstrained numeric accepts infinity, while a precision limit excludes it.
- [Money](types/datatype-money.case) uses a signed 64-bit count of the smallest units. Here `lc_monetary=C` gives two
  fractional digits and a dollar sign. Dividing by an integer truncates toward zero to $0.50. Cast to numeric first to
  retain 0.505. Check locale before exchanging formatted money, and store a currency code separately when needed.
- [Floating point](types/datatype-float.case) can lose the distinction between adjacent integers. PostgreSQL treats NaN
  as equal to itself and greater than positive infinity for consistent ordering and indexing. The strict upper bound
  therefore excludes both. NULL comparisons yield unknown. Division by zero raises `22012`.

## Check the meter metadata

The runner checks these examples before grading the view. Compare your predictions with the lines above `Checked` for
each topic. The metadata examples are independent of the settlement rows.

- [Characters](types/datatype-character.case) count `é` once but need two UTF-8 bytes. Padding to three characters adds
  two one-byte spaces. Casting `éx` to `varchar(1)` keeps `é`. Inserting it directly fails with `22001` unless the
  excess characters are spaces. Fixed-width character comparisons ignore trailing spaces. Text comparisons here retain
  them.
- [Binary data](types/datatype-binary.case) can contain zero bytes, unlike text. Hex `00ff` stores two bytes, indexed
  from zero. Index 2 fails with `2202E`. Each byte needs two hex digits, so a lone digit fails with `22023`.
- [Bits](types/datatype-bit.case) cast to a fixed width by padding zeros or truncating on the right. Direct assignment
  requires the exact width (`22026`). A varying width allows shorter values but rejects excess bits on insertion.
- [Boolean input](types/datatype-boolean.case) accepts unique prefixes. Both on and off start with `o`, so it fails with
  `22P02`. True decides OR and false decides AND, even with an unknown operand. True AND unknown stays unknown, and
  unknown fails the IS FALSE test. The result is `t|f|t|f`.
- [Dates and times](types/datatype-datetime.case) reject February 29 in 1900 (`22008`). The year 2000 is divisible by
  400 and has a leap day. Rounding can reach `24:00:00`. A timestamp without time zone ignores an input offset. With
  time zone, midnight at +02 represents 22:00 UTC the previous day. For `timetz`, equal UTC clock readings with
  different offsets still compare unequal because the offset breaks ties.
- [Intervals](types/datatype-interval-input.case) keep months, days and time separately. A month from January 31 lands
  on February 29 in 2024, while 30 days reaches March 1. Across the New York spring clock change, adding a day to local
  noon preserves noon. Adding 24 hours reaches 13:00.
- [Network addresses](types/datatype-net-types.case) can retain host bits in `inet`. Direct `cidr` input rejects nonzero
  host bits (`22P02`), while converting from `inet` clears them to give `192.0.2.0/24`. Prefix lengths stop at 32 for
  IPv4 and 128 for IPv6. Six-byte input to `macaddr8` gains `ff:fe` in the middle.
- [Geometry](types/datatype-geometric.case) includes the point (3,4) on the circle of radius five centered at the
  origin. A zero-length segment is valid, but coincident points cannot define a line (`22P02`). Path delimiters
  determine whether a path is closed, even when the endpoints coincide.
- [XML](types/datatype-xml.case) accepts two sibling elements as content. A document requires a single root (`2200M`).
  Even content rejects an unclosed element (`2200N`).
- [UUIDs](types/datatype-uuid.case) accept braces, uppercase and omitted hyphens. Output is always lowercase with
  standard grouping, here `a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11`. A missing digit or a nonhex digit gives `22P02`.

## Check structured values and server types

A batch includes ordered stages, optional tags and periods of activity. Before opening each case, predict what survives
input and what the server can store. In particular, decide whether the following expressions return a value, return SQL
NULL or fail. For a failure, predict the SQLSTATE.

```sql
SELECT ('[0:1]={4,5}'::int[])[2];
SELECT int4range(2,2,'[]'), '{[1,2),[2,4)}'::int4multirange;
SELECT '[null]'::jsonb->0 IS NULL, '[null]'::jsonb->>0 IS NULL;
SELECT jsonb_path_query_first('[4,5]', 'strict $[2]');
SELECT pg_visible_in_snapshot('11', '10:12:10');
CREATE TEMP TABLE raw_tag (v record);
```

- [Serial declarations](types/datatype-serial.case) create integer columns with sequence defaults. The stored widths are
  smallint, integer and bigint. A smallserial sequence that issues 32767 is exhausted on its next call (`2200H`). A cast
  to `serial` fails because the shorthand names no actual type (`42704`).
- [Enums](types/datatype-enum.case) sort by declaration order, so a stage declared as `new` before `active` sorts first.
  Labels are case-sensitive. Input `New` fails with `22P02`.
- [Arrays](types/arrays.case) can start at zero. Here subscript 0 gives 4 and subscript 2 gives NULL. An empty array has
  zero elements. Nested arrays must be rectangular, so uneven rows fail with `2202E`.
- [Composites](types/rowtypes.case) distinguish an empty field in `(1,)` from the empty string in `(1,"")`. The former
  gives NULL. Omitting the second field altogether gives `22P02`.
- [Domains](types/domains.case) apply a check when converting to the domain. A percentage bounded by 0 and 100 accepts
  both endpoints and rejects 101 (`23514`). NULL makes this check unknown and passes. Add a column `NOT NULL` constraint
  when the value is required.
- [Ranges and multiranges](types/rangetypes.case) treat `[2,2)` as empty. The integer singleton `[2,2]` becomes `[2,3)`.
  A NULL upper bound in the constructor leaves the range open above. Multiranges discard empty members, sort intervals
  and merge touching intervals, here producing `{[1,4),[5,6)}` with a gap at 4. Reversing the bounds fails with `22000`
  even inside a multirange.
- [Object identifiers](types/datatype-oid.case) fit unsigned 32-bit values. Text input above 4294967295 fails with
  `22003`. A `regclass` cast resolves a relation name and fails with `42P01` for a missing relation. Use `to_regclass`
  for a lookup that returns NULL on a miss.
- [WAL positions](types/datatype-pg-lsn.case) use two hexadecimal halves. Adding a byte to `0/FFFFFFFF` carries into
  `1/0`. Subtract positions to measure bytes. Nine digits in the lower half fail with `22P02`.
- [Snapshots](types/functions-info-snapshot.case) encode minimum, upper bound and in-progress IDs. For the synthetic
  snapshot `10:12:10`, 9 precedes the minimum, 10 is in progress, 11 is below 12 and absent from the list, and 12
  reaches the exclusive upper bound. The visibility tests give `t|f|t|f`. Listing 12 as in progress fails with `22P02`.
  Use top-level transaction IDs for this test.
- [Text search](types/datatype-textsearch.case) clamps a vector position of 16384 to 16383 and rejects zero (`42601`).
  The phrase query `a <-> b` needs consecutive positions. Without positions the same lexemes fail to match. A dangling
  AND operator fails query input with `42601`.
- [JSON](types/datatype-json.case) preserves duplicate keys in the input text. Converting to `jsonb` keeps the last
  value. For `[null]`, element 0 is JSON null, extracting its text gives SQL NULL and element 1 is missing, giving SQL
  NULL even with `->`. A trailing comma fails parsing (`22P02`). A JSON string containing the escape `\u0000` cannot
  become PostgreSQL text during `jsonb` input (`22P05`).
- [JSON paths](types/datatype-jsonpath.case) count from zero. For `[4,5]`, `$[last]` finds 5. A lax lookup at index 2
  finds no item and the first-result function returns NULL. Strict evaluation raises `22033`.
- [Pseudo-types](types/datatype-pseudo.case) describe function interfaces. A polymorphic argument such as `anyelement`
  stands for a concrete type resolved at the call site. Appending an integer to an integer array returns `integer[]`. An
  anonymous row has type `record`, and `trigger` marks a function called by the trigger manager. None of these three
  pseudo-types can declare a table column (`42P16`). Use a named composite to store a row with known fields.

## Depot practice

Close the example and write your own view in `depot-types.sql`. Depot includes a NULL reading, a negative reading, a
cent tie and a value just below the overflow threshold. Predict which amounts survive and what cents they carry. Try
dropping the lower bound, then returning unconstrained numeric. Explain each rejection and repair the view.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh types "$pin" depot depot-types.sql
done
```
