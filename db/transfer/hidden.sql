INSERT INTO
    meter
VALUES
    ('A', 4, 1),
    ('D', 1, 0);

INSERT INTO
    assay
VALUES
    ('C', 2, true, 0),
    ('A', 3, true, NULL);

INSERT INTO
    outage
VALUES
    ('D', 0, 60),
    ('B', 11, 49);

INSERT INTO
    parcel
VALUES
    (7, 10),
    (8, 3);

INSERT INTO
    visit
VALUES
    (5, 'A', 5);

INSERT INTO
    tariff
VALUES
    ('C', 9, 1, 12);

INSERT INTO
    leg
VALUES
    ('D', 'E', 1),
    ('E', 'A', 1),
    ('A', 'D', 7),
    ('X', 'A', 2);

INSERT INTO
    component
VALUES
    ('box', 'hinge', 1),
    ('hinge', 'bolt', 2);

INSERT INTO
    applicant
VALUES
    (9, 'music', 0),
    (10, 'math', 11);

INSERT INTO
    lot
VALUES
    (0, 7, 3);

INSERT INTO
    reading
VALUES
    ('D', 4, true),
    ('D', 5, false),
    ('B', 2, false);

INSERT INTO
    drill
VALUES
    (4, 300, 300, 399, 0, 90),
    (5, 30, NULL, 35, 5, 9);

INSERT INTO
    archive_copy
VALUES
    (3, true),
    (6, false),
    (8, true);

INSERT INTO
    rollout_read
VALUES
    (5, NULL, 'e', true),
    (6, 'f', 'g', false);

INSERT INTO
    pool_budget
VALUES
    ('archive', 41, 1, 4, 6),
    ('audit', 10, 1, 9, 3);

INSERT INTO
    alert_event
VALUES
    ('db', 9, false),
    ('api', 4, true),
    ('api', 5, false),
    ('api', 8, true);

INSERT INTO
    promotion_event
VALUES
    (4, 'ack'),
    (4, 'new'),
    (4, 'new'),
    (5, 'new');

INSERT INTO
    canary
VALUES
    (4, 10, NULL, true),
    (5, 0, 1, true),
    (6, 80, 80, NULL);

-- An unscored applicant must not displace the second ranked score.
INSERT INTO
    applicant
VALUES
    (11, 'music', 3);
