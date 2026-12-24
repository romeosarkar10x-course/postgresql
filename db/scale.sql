-- One stall dominates the workload. The final stall still has no sales.
INSERT INTO
    orders (id, merchant_id, customer_id, status, placed_at, total, details)
SELECT
    10000 + n,
    CASE
        WHEN n % 10 = 0 THEN 2 + (n / 10) % 4
        ELSE 1
    END,
    1 + n % 40,
    CASE
        WHEN n % 13 = 0 THEN 'pending'
        ELSE 'paid'
    END,
    timestamptz '2025-01-01 00:00:00+00' + ((n % 7776000) * interval '75 seconds'),
    10 + n % 101,
    jsonb_build_object('delivery', 'ferry')
FROM
    generate_series(1, 60000) AS n;

INSERT INTO
    payments
SELECT
    100000 + id,
    id,
    'captured',
    total
FROM
    orders
WHERE
    id > 10000
    AND status = 'paid';

INSERT INTO
    order_items
SELECT
    100000 + id,
    id,
    1,
    total
FROM
    orders
WHERE
    id > 10000;

ANALYZE merchants;

ANALYZE orders;

ANALYZE payments;

ANALYZE order_items;
