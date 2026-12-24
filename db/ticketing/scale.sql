INSERT INTO
    tickets
SELECT
    n,
    CASE
        WHEN n % 10 = 0 THEN 2
        ELSE 1
    END,
    'sold',
    n % 99,
    '{}'::jsonb
FROM
    generate_series(100, 60099) n;

ANALYZE tickets;
