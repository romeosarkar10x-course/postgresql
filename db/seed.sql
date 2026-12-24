-- Loaded into a fresh quest schema. Fixed IDs let learners trace the same receipt across sessions.
CREATE TABLE merchants (id integer PRIMARY KEY, name text NOT NULL, district text NOT NULL);

CREATE TABLE customers (id integer PRIMARY KEY, name text NOT NULL);

CREATE TABLE orders (
    id integer PRIMARY KEY,
    merchant_id integer NOT NULL REFERENCES merchants,
    customer_id integer REFERENCES customers,
    status text NOT NULL,
    placed_at timestamptz NOT NULL,
    total numeric(12, 2) NOT NULL CHECK (total >= 0),
    details jsonb NOT NULL DEFAULT '{}'
);

CREATE TABLE payments (
    id integer PRIMARY KEY,
    order_id integer NOT NULL REFERENCES orders,
    status text NOT NULL,
    amount numeric(12, 2) NOT NULL CHECK (amount >= 0)
);

CREATE TABLE order_items (
    id integer PRIMARY KEY,
    order_id integer NOT NULL REFERENCES orders,
    quantity integer NOT NULL CHECK (quantity > 0),
    unit_price numeric(12, 2) NOT NULL
);

INSERT INTO
    merchants
VALUES
    (1, 'Lantern House', 'Quay'),
    (2, 'Copper Kettle', 'Market'),
    (3, 'Paper Moon', 'Market'),
    (4, 'North Ropeworks', 'Quay'),
    (5, 'Juniper Spice', 'Hillside'),
    (6, 'Glass Gull', 'Hillside');

INSERT INTO
    customers
SELECT
    n,
    'Customer ' || n
FROM
    generate_series(1, 40) AS n;

INSERT INTO
    orders (id, merchant_id, customer_id, status, placed_at, total, details)
SELECT
    n,
    1 + n % 5,
    CASE
        WHEN n % 23 <> 0 THEN 1 + n % 40
    END,
    CASE
        WHEN n <= 100 THEN 'paid'
        ELSE 'pending'
    END,
    timestamptz '2025-01-04 12:00:00+00' + ((n / 2) * interval '1 day'),
    20 + (n % 13) * 6,
    jsonb_build_object(
        'delivery',
        CASE
            WHEN n % 3 = 0 THEN 'ferry'
            ELSE 'pickup'
        END
    )
FROM
    generate_series(1, 101) AS n;

-- 100 initial rows plus 27 extra payment events. Order 100 awaits reconciliation.
INSERT INTO
    payments
SELECT
    id,
    id,
    CASE
        WHEN id = 100 THEN 'pending'
        ELSE 'captured'
    END,
    CASE
        WHEN id <= 24 THEN total / 2
        ELSE total
    END
FROM
    orders
WHERE
    status = 'paid';

INSERT INTO
    payments
SELECT
    100 + id,
    id,
    CASE
        WHEN id <= 24 THEN 'captured'
        ELSE 'refunded'
    END,
    CASE
        WHEN id <= 24 THEN total / 2
        ELSE 2
    END
FROM
    orders
WHERE
    id <= 27;

INSERT INTO
    order_items
SELECT
    id,
    id,
    1,
    CASE
        WHEN id % 4 = 0 THEN total / 2
        ELSE total
    END
FROM
    orders;

INSERT INTO
    order_items
SELECT
    1000 + id,
    id,
    1,
    total / 2
FROM
    orders
WHERE
    id % 4 = 0;

-- Historical statement aggregates and berth reservations for the analysis studios.
CREATE TABLE workload_samples (
    query_name text PRIMARY KEY,
    calls_before bigint NOT NULL,
    calls_after bigint NOT NULL,
    ms_before numeric NOT NULL,
    ms_after numeric NOT NULL
);

INSERT INTO
    workload_samples
VALUES
    ('receipt lookup', 100, 1100, 500, 6500),
    ('monthly report', 10, 12, 9000, 14000),
    ('idle report', 7, 7, 91, 91);

CREATE TABLE bookings (
    id integer PRIMARY KEY,
    berth text NOT NULL,
    starts_at timestamptz NOT NULL,
    ends_at timestamptz NOT NULL CHECK (ends_at > starts_at)
);

INSERT INTO
    bookings
VALUES
    (1, 'A', '2025-02-01 09:00+00', '2025-02-01 12:00+00'),
    (2, 'A', '2025-02-01 12:00+00', '2025-02-01 14:00+00'),
    (3, 'A', '2025-02-01 11:00+00', '2025-02-01 13:00+00'),
    (4, 'B', '2025-02-01 10:00+00', '2025-02-01 15:00+00');

ANALYZE merchants;

ANALYZE customers;

ANALYZE orders;

ANALYZE payments;

ANALYZE order_items;

ANALYZE bookings;

ANALYZE workload_samples;

CREATE TYPE order_stage AS ENUM('pending', 'paid', 'refunded');
