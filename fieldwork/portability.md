# Port the dispatch report to SQLite

For each dock, find the latest shipment on or before 2 January 2026. Break ties by greatest shipment ID. Include every
charge on that shipment, even repeated amounts and refunds. Return zero for an uncharged shipment. Omit docks with no
qualifying shipment. Return dock, shipment ID and total cents in ascending dock order. Both numbers must be integers.

Read the [fixture](portability/setup.case) and [PostgreSQL report](portability/report.case). Predict the rows and which
expressions SQLite will reject. Dates in this dataset are valid, fixed-width ISO calendar dates. The dock codes are
uppercase ASCII. These assumptions make text comparisons sufficient on both engines.

## Harbour walkthrough

Use Python 3.11+ with SQLite 3.31+ and Docker. Run from the repository root. Cache both images once. Each invocation
starts a fresh offline PostgreSQL container and removes it before running the SQLite port in memory on the host. Use
your own trusted query. The checker accepts one read-only statement with a limited set of [functions](portability.py), a
memory cap on SQLite and an instruction budget.

```sh
for pin in 17.12 18.7; do
    docker pull --platform linux/amd64 "$(sh manual/postgres-image.sh "$pin")"
done
cat > harbour-port.sql << 'SQL'
WITH ranked AS (
    SELECT dock, id, row_number() OVER (
        PARTITION BY dock ORDER BY shipped DESC, id DESC
    ) AS position
    FROM shipment WHERE shipped <= '2026-01-02'
)
SELECT dock, id, coalesce(sum(cents),0)
FROM ranked LEFT JOIN charge ON shipment_id=id
WHERE position=1
GROUP BY dock, id ORDER BY dock;
SQL
for pin in 17.12 18.7; do
    ./fieldwork/run.sh portability "$pin" harbour harbour-port.sql
done
```

Expect both initial reports to contain `[('A', 2, 55), ('B', 3, 0)]`. A's newer shipment misses the cutoff. Two rows tie
on the last valid day, so ID 2 wins. Its charges are 30 + 30 − 5. Ranking after the join risks selecting a single
charge. Rank shipments first, then keep the unmatched B row with a left join. The sum there is NULL until coalesced.

The runner repeats your query on a fresh copy with [two extra shipments](portability/retest.case). A now has a later
tie-breaker with 12 cents. C gains its first qualifying shipment with zero cents. A constant report fails this second
comparison on either site.

## Explain four differences

Run the lab and compare the two outputs for each linked one-statement case. Use the appendix links for your pin.
Appendix A ([17](https://www.postgresql.org/docs/17/errcodes-appendix.html),
[18](https://www.postgresql.org/docs/18/errcodes-appendix.html)) decodes PostgreSQL SQLSTATEs. Record the SQLite
diagnostic or value separately. SQLite does not return these PostgreSQL codes.

- **[Keyword](portability/keyword.case)**. PostgreSQL rejects unquoted `analyse` as a table name with 42601
  (syntax_error). SQLite creates the table. Check its reserved status in Appendix C
  ([17](https://www.postgresql.org/docs/17/sql-keywords-appendix.html),
  [18](https://www.postgresql.org/docs/18/sql-keywords-appendix.html)). Rename it or double-quote it consistently.
- **[Syntax](portability/syntax.case)**. PostgreSQL returns 1. SQLite reports a syntax error at ON. Replace DISTINCT ON
  with an ordered window and an outer filter. Appendix D.1
  ([17](https://www.postgresql.org/docs/17/features-sql-standard.html),
  [18](https://www.postgresql.org/docs/18/features-sql-standard.html)) lists elementary OLAP operations under T611. This
  is a starting point for a shared query. PostgreSQL conformance alone cannot establish SQLite support.
- **[Behavior](portability/behavior.case)**. Both engines parse the expression. PostgreSQL interprets the slash date as
  2026-01-02 with DateStyle ISO, MDY. SQLite returns NULL, silently removing matches in a date comparison. Follow the
  numeric field order in Appendix B.1 ([17](https://www.postgresql.org/docs/17/datetime-input-rules.html),
  [18](https://www.postgresql.org/docs/18/datetime-input-rules.html)). Normalize dates before loading the text column.
- **[Limit](portability/limit.case)**. The names differ in byte 64. SQLite creates both columns. PostgreSQL truncates
  each identifier to the same 63 bytes and raises 42701 (duplicate_column). See Appendix K
  ([17](https://www.postgresql.org/docs/17/limits.html), [18](https://www.postgresql.org/docs/18/limits.html)). Put
  distinguishing characters early and budget in bytes, including when quoting identifiers.

## Depot practice

Close the example. Predict the result after the [extra deliveries](portability/depot.case). Write a new query in
`depot-port.sql` using a correlated subquery to rule out later qualifying shipments. Explain why taking the greatest ID
per dock fails. Try dropping the tie-breaker or summing distinct amounts and identify the first wrong row.

```sh
for pin in 17.12 18.7; do
    ./fieldwork/run.sh portability "$pin" depot depot-port.sql
done
```

Keep both engine versions, your prediction, query, ordered rows, the four probes with classifications, diagnostics,
repairs and cleanup evidence. Explain which assumptions would fail with localized dates or very large totals.
