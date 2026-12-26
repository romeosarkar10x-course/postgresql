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

## Depot practice

Close the example and write your own view in `depot-types.sql`. Depot includes a NULL reading, a negative reading, a
cent tie and a value just below the overflow threshold. Predict which amounts survive and what cents they carry. Try
dropping the lower bound, then returning unconstrained numeric. Explain each rejection and repair the view.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh types "$pin" depot depot-types.sql
done
```
