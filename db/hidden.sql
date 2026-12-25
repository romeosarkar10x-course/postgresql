-- A merchant with no sales, an unmatched paid order, equal capture amounts and a time boundary.
INSERT INTO
    merchants
VALUES
    (71, 'South Ferry', 'Quay'),
    (72, '--Sailmaker & Co. 42!', 'Quay');

INSERT INTO
    orders (id, merchant_id, customer_id, status, placed_at, total)
VALUES
    (901, 71, NULL, 'paid', '2025-03-01 00:00:00+00', 40),
    (902, 71, 1, 'paid', '2025-03-01 00:00:00+00', 40),
    (903, 1, 1, 'pending', '2025-02-28 23:59:59+00', 40),
    (904, 1, 1, 'paid', '2025-03-01 00:00:00+00', 0);

INSERT INTO
    payments
VALUES
    (901, 902, 'captured', 20),
    (902, 902, 'captured', 20),
    (903, 903, 'pending', 40),
    (904, 904, 'failed', 9);

INSERT INTO
    order_items
VALUES
    (901, 901, 2, 20),
    (902, 902, 1, 40),
    (903, 903, 1, 40);

UPDATE workload_samples
SET
    calls_after = 17,
    ms_after = 20000
WHERE
    query_name = 'monthly report';

INSERT INTO
    workload_samples
VALUES
    ('payout audit', 2, 5, 1.2, 20.8);

INSERT INTO
    bookings
VALUES
    (81, 'B', '2025-02-01 14:59+00', '2025-02-01 18:00+00'),
    (82, 'B', '2025-02-01 18:00+00', '2025-02-01 20:00+00');

INSERT INTO
    customers
VALUES
    (71, 'New arrival');

INSERT INTO
    orders (id, merchant_id, customer_id, status, placed_at, total)
VALUES
    (905, 1, 71, 'pending', '2025-02-28 23:59:59.999999+00', 12),
    (906, 1, 2, 'paid', '2025-03-01 00:00+00', 17),
    (907, 1, 2, 'paid', '2025-03-01 00:00+00', 21),
    (908, 2, 1, 'paid', '2025-02-01 00:00+00', 31);

INSERT INTO
    payments
VALUES
    (905, 906, 'captured', 12),
    (906, 906, 'captured', 5),
    (907, 906, 'failed', 10),
    (908, 907, 'captured', 4),
    (909, 907, 'captured', 4);

INSERT INTO
    order_items
VALUES
    (906, 906, 2, 8),
    (908, 908, 1, 31);

-- Only the first index covers all rows with the foreign key as its leading column.
CREATE INDEX ON payments (order_id, status);

CREATE INDEX ON order_items (quantity, order_id);

CREATE INDEX ON orders (merchant_id)
WHERE
    status = 'paid';

-- A column policy can diverge from its type default without rewriting existing rows.
ALTER TABLE orders
ALTER COLUMN details
SET
    STORAGE EXTERNAL;

-- A guest at stall 1 distinguishes exclusive routing from an inclusive OR.
-- For a new buyer, the cheaper receipt came second at the same timestamp.
INSERT INTO
    customers
VALUES
    (72, 'Late shopper');

INSERT INTO
    orders (id, merchant_id, customer_id, status, placed_at, total)
VALUES
    (909, 1, NULL, 'paid', '2025-03-02 12:00+00', 19),
    (910, 2, 72, 'paid', '2025-03-02 13:00+00', 30),
    (911, 2, 72, 'paid', '2025-03-02 13:00+00', 25);

-- Two matching vouchers, each for the extended line value.
INSERT INTO
    order_items
VALUES
    (907, 907, 2, 2),
    (1907, 907, 2, 2);

-- Preserve an internal opening between bookings at berth A.
INSERT INTO
    bookings
VALUES
    (83, 'A', '2025-02-01 16:00+00', '2025-02-01 17:00+00');
