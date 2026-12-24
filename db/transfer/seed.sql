CREATE TABLE meter AS
SELECT
    *
FROM
    (
        VALUES
            ('A', 1, 97),
            ('A', 2, 3),
            ('A', 3, 9),
            ('B', 1, 25),
            ('B', 2, 25),
            ('C', 1, 8)
    ) AS data (device, tick, reading);

CREATE TABLE assay AS
SELECT
    *
FROM
    (
        VALUES
            ('A', 1, true, 8),
            ('A', 2, false, 9),
            ('B', 1, true, 5),
            ('B', 2, true, NULL),
            ('C', 1, false, 7)
    ) AS data (sample, rev, approved, score);

CREATE TABLE outage AS
SELECT
    *
FROM
    (
        VALUES
            ('A', -5, 12),
            ('A', 8, 20),
            ('A', 20, 25),
            ('A', 40, 80),
            ('B', 70, 75),
            ('C', 5, 10),
            ('C', 5, 10)
    ) AS data (machine, start_min, stop_min);

CREATE TABLE parcel AS
SELECT
    *
FROM
    (
        VALUES
            (1, 6),
            (2, 5),
            (3, 4),
            (4, 2),
            (5, 8),
            (6, 1)
    ) AS data (seq, kg);

CREATE TABLE visit AS
SELECT
    *
FROM
    (
        VALUES
            (1, 'A', 2),
            (2, 'A', 4),
            (3, 'B', 1),
            (4, 'C', 9)
    ) AS data (id, plan, day_no);

CREATE TABLE tariff AS
SELECT
    *
FROM
    (
        VALUES
            ('A', 1, 1, 50),
            ('A', 4, 1, 60),
            ('A', 4, 2, 55),
            ('B', 3, 1, 70)
    ) AS data (plan, valid_from, revision, fee);

CREATE TABLE leg AS
SELECT
    *
FROM
    (
        VALUES
            ('A', 'B', 4),
            ('A', 'C', 3),
            ('C', 'B', 1),
            ('B', 'D', 5),
            ('C', 'D', 6),
            ('B', 'A', 1),
            ('A', 'D', 12)
    ) AS data (src, dst, cost);

CREATE TABLE component AS
SELECT
    *
FROM
    (
        VALUES
            ('kit', 'box', 2),
            ('kit', 'lid', 1),
            ('box', 'bolt', 3),
            ('box', 'panel', 2),
            ('lid', 'bolt', 2),
            ('lid', 'panel', 1)
    ) AS data (parent, part, qty);

CREATE TABLE applicant AS
SELECT
    *
FROM
    (
        VALUES
            (1, 'art', 9),
            (2, 'art', 8),
            (3, 'art', 8),
            (4, 'art', 7),
            (5, 'math', 10),
            (6, 'math', 10),
            (7, 'math', 9),
            (8, 'music', NULL)
    ) AS data (id, course, score);

CREATE TABLE lot AS
SELECT
    *
FROM
    (
        VALUES
            (1, 4, 10),
            (2, 6, 12),
            (3, 3, 9),
            (4, 5, 11)
    ) AS data (id, units, cost);

CREATE TABLE reading AS
SELECT
    *
FROM
    (
        VALUES
            ('A', 1, true),
            ('A', 2, true),
            ('A', 3, false),
            ('A', 4, false),
            ('B', 1, true),
            ('B', 3, false),
            ('C', 1, true),
            ('C', 2, NULL),
            ('C', 3, false)
    ) AS data (sensor, tick, bad);

CREATE TABLE drill (id int, incident_s int, restored_through_s int, online_s int, rpo_s int, rto_s int);

INSERT INTO
    drill
VALUES
    (1, 100, 90, 140, 10, 40),
    (2, 90, 60, 130, 10, 50),
    (3, 100, 98, NULL, 5, 30);

CREATE TABLE archive_copy (segment int, readable boolean);

INSERT INTO
    archive_copy
VALUES
    (1, true),
    (2, false),
    (2, true),
    (4, true),
    (5, true);

CREATE TABLE rollout_read (id int, old_value text, new_value text, copied boolean);

INSERT INTO
    rollout_read
VALUES
    (1, 'a', 'a', true),
    (2, 'b', NULL, true),
    (3, NULL, NULL, true),
    (4, 'd', 'd', false);

CREATE TABLE pool_budget (service text, max_clients int, admin_slots int, other_sessions int, replicas int);

INSERT INTO
    pool_budget
VALUES
    ('store', 100, 5, 12, 4),
    ('pay', 20, 3, 19, 2);

CREATE TABLE alert_event (service text, tick int, firing boolean);

INSERT INTO
    alert_event
VALUES
    ('db', 1, true),
    ('db', 2, true),
    ('db', 4, false),
    ('db', 7, true),
    ('api', 2, false);

CREATE TABLE promotion_event (request_id int, source text);

INSERT INTO
    promotion_event
VALUES
    (1, 'ack'),
    (1, 'new'),
    (2, 'ack'),
    (3, 'new'),
    (3, 'new');

CREATE TABLE canary (query_id int, old_ms int, new_ms int, same_rows boolean);

INSERT INTO
    canary
VALUES
    (1, 100, 120, true),
    (2, 101, 122, true),
    (3, 500, 40, false);
