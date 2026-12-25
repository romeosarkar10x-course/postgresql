CREATE TABLE customers (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL,
    email text UNIQUE
);

CREATE TABLE orders (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id integer REFERENCES customers,
    status text NOT NULL CHECK (status IN ('paid', 'pending', 'refunded')),
    total numeric(10, 2) NOT NULL CHECK (total >= 0),
    placed_at timestamptz NOT NULL
);

CREATE TABLE order_items (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id integer NOT NULL REFERENCES orders ON DELETE CASCADE,
    product text NOT NULL,
    units integer NOT NULL CHECK (units > 0),
    unit_price numeric(10, 2) NOT NULL CHECK (unit_price >= 0)
);

CREATE INDEX paid_customer ON orders (customer_id, placed_at DESC)
WHERE
    status = 'paid';

INSERT INTO
    customers (name, email)
VALUES
    ('Ada Roy', 'ada@example.test'),
    ('Ren Li', 'ren@example.test'),
    ('Inés Shah', NULL),
    ('Sam Dey', 'sam@example.test');

INSERT INTO
    orders (customer_id, status, total, placed_at)
VALUES
    (1, 'paid', 32.50, '2025-01-31 23:59:59+00'),
    (2, 'paid', 18, '2025-02-01 00:00+00'),
    (NULL, 'paid', 12.25, '2025-02-01 09:00+00'),
    (3, 'pending', 45, '2025-02-14 12:30+00'),
    (1, 'refunded', 9, '2025-02-18 16:00+00'),
    (2, 'paid', 20, '2025-02-28 18:00+00');

INSERT INTO
    order_items (order_id, product, units, unit_price)
VALUES
    (1, 'Tea', 2, 12.50),
    (1, 'Cup', 1, 7.50),
    (2, 'Ink', 3, 6),
    (3, 'Notebook', 1, 12.25),
    (4, 'Lantern', 3, 15),
    (5, 'Soap', 1, 9),
    (6, 'Café beans', 1, 10),
    (6, 'Café beans', 1, 10);
