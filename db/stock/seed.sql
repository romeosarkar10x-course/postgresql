CREATE TABLE stock (id integer PRIMARY KEY, units integer NOT NULL);

CREATE TABLE staging (id integer, revision integer, units integer NOT NULL, PRIMARY KEY (id, revision));

INSERT INTO
    stock
VALUES
    (1, -2),
    (2, 9),
    (3, 0);

INSERT INTO
    staging
VALUES
    (2, 3, 12),
    (2, 1, 5),
    (5, 1, 7);
