CREATE FUNCTION safe_fee (integer) RETURNS integer LANGUAGE sql IMMUTABLE STRICT AS $$
 SELECT ceil($1::numeric/20)::int
$$;

REVOKE
EXECUTE ON FUNCTION safe_fee (integer)
FROM
    PUBLIC;

CREATE PROCEDURE move_cash (src int, dst int, amount int) LANGUAGE plpgsql AS $$
BEGIN
 UPDATE tills SET balance=balance-amount WHERE id=src;
 IF NOT FOUND THEN RAISE NO_DATA_FOUND; END IF;
 UPDATE tills SET balance=balance+amount WHERE id=dst;
 IF NOT FOUND THEN RAISE NO_DATA_FOUND; END IF;
END
$$;

CREATE FUNCTION log_amount () RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO audit VALUES(new.id,old.balance,new.balance);
 RETURN NULL;
END
$$;

CREATE TRIGGER changed
AFTER UPDATE ON tills FOR EACH ROW WHEN (old.balance IS DISTINCT FROM new.balance)
EXECUTE FUNCTION log_amount ();
