INSERT INTO
    venues
VALUES
    (5, 6, 'Closed'),
    (6, 5, 'Works'),
    (7, 3, 'Upper');

INSERT INTO
    events
VALUES
    (4, 7, 0),
    (5, 1, 7);

INSERT INTO
    tickets
VALUES
    (4, 4, 'sold', 0, '{"tags":["backstage-access"]}'),
    (5, 5, 'sold', 51, '{"tags":["vip","access"]}'),
    (6, 1, 'held', 90, '{}');

-- A hold priced between the cheapest and most expensive sold seats.
INSERT INTO
    tickets
VALUES
    (7, 1, 'held', 35, '{}');

-- The largest fractional cashback does not follow the largest whole share.
INSERT INTO
    tickets
VALUES
    (8, 3, 'sold', 1, '{}');
