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

## Harbour walkthrough

From the repository root, cache both images. Supply a trusted SQL file containing one read-only query. The runner
invokes psql as the disposable cluster owner with read-only transactions by default.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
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
