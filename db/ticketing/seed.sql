CREATE TABLE venues (id integer PRIMARY KEY, parent_id integer REFERENCES venues, name text NOT NULL);

CREATE TABLE events (id integer PRIMARY KEY, venue_id integer REFERENCES venues, capacity integer NOT NULL);

CREATE TABLE tickets (
    id integer PRIMARY KEY,
    event_id integer NOT NULL REFERENCES events,
    state text NOT NULL,
    price integer NOT NULL,
    metadata jsonb NOT NULL
);

INSERT INTO
    venues
VALUES
    (1, NULL, 'Opera'),
    (2, 1, 'Balcony'),
    (3, 2, 'Box'),
    (4, NULL, 'Garden');

INSERT INTO
    events
VALUES
    (1, 2, 30),
    (2, 3, 10),
    (3, 4, 120);

INSERT INTO
    tickets
VALUES
    (1, 1, 'sold', 41, '{"tags":["access"]}'),
    (2, 1, 'sold', 30, '{}'),
    (3, 2, 'held', 35, '{"tags":["access"]}');
