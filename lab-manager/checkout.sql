-- Use explicit probe IDs. nextval would advance the restored sequences even
-- on rollback, changing the result of a second verification.
BEGIN;

INSERT INTO
    orders (id, customer_id, status, total, placed_at)
OVERRIDING SYSTEM VALUE
VALUES
    (-1, 1, 'pending', 5, now());

INSERT INTO
    order_items (id, order_id, product, units, unit_price)
OVERRIDING SYSTEM VALUE
VALUES
    (-1, -1, 'Probe', 2, 2.50);

DO $$
BEGIN
    IF (SELECT sum(units * unit_price) FROM order_items WHERE order_id = -1) IS DISTINCT FROM 5 THEN
        RAISE EXCEPTION 'Checkout total differs';
    END IF;
    BEGIN
        UPDATE order_items SET units = 0 WHERE id = -1;
        RAISE EXCEPTION 'Zero units accepted';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    DELETE FROM orders WHERE id = -1;
    IF EXISTS (SELECT FROM order_items WHERE id = -1) THEN
        RAISE EXCEPTION 'Cascade failed';
    END IF;
END $$;

ROLLBACK;
