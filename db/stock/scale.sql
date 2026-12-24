INSERT INTO
    stock
SELECT
    n,
    n % 23
FROM
    generate_series(100, 60099) n;

ANALYZE stock;
