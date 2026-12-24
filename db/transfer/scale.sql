-- A larger sensor stream for comparing adjacent-row strategies.
INSERT INTO
    reading
SELECT
    'station-' || (n / 1000),
    n % 1000,
    n % 17 = 0
FROM
    generate_series(0, 59999) AS s (n);

ANALYZE reading;
