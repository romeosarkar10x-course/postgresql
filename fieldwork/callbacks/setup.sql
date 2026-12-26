CREATE FUNCTION feed_handler () RETURNS fdw_handler AS 'lab_foreign',
'lab_foreign' LANGUAGE C;

CREATE FOREIGN DATA WRAPPER feed HANDLER feed_handler;

CREATE SERVER depot FOREIGN DATA WRAPPER feed;

CREATE FOREIGN TABLE parcel_feed (id integer) SERVER depot;

CREATE FUNCTION lab_sample (internal) RETURNS tsm_handler AS 'lab_methods',
'lab_sample' LANGUAGE C;

CREATE FUNCTION lab_heap (internal) RETURNS table_am_handler AS 'lab_methods',
'lab_heap' LANGUAGE C;

CREATE ACCESS METHOD traced_heap TYPE TABLE HANDLER lab_heap;

CREATE FUNCTION lab_gist (internal) RETURNS index_am_handler AS 'lab_methods',
'lab_gist' LANGUAGE C;

CREATE ACCESS METHOD traced_gist TYPE INDEX HANDLER lab_gist;

CREATE OPERATOR CLASS parcel_ops DEFAULT FOR TYPE box USING traced_gist AS OPERATOR 3 &&,
FUNCTION 1 gist_box_consistent (internal, box, smallint, oid, internal),
FUNCTION 2 gist_box_union (internal, internal),
FUNCTION 5 gist_box_penalty (internal, internal, internal),
FUNCTION 6 gist_box_picksplit (internal, internal),
FUNCTION 7 gist_box_same (box, box, internal);

CREATE TABLE parcel_heap (id integer) USING heap;

INSERT INTO
    parcel_heap
VALUES
    (1),
    (2),
    (3);

CREATE TABLE parcel_trace USING traced_heap AS
SELECT
    *
FROM
    parcel_heap;

CREATE TABLE parcel_index AS
SELECT
    *
FROM
    parcel_heap;

CREATE INDEX traced ON parcel_index USING traced_gist (box(point(id, id), point(id, id)));

CREATE FUNCTION mark (integer) RETURNS pg_lsn AS 'lab_wal',
'lab_mark' LANGUAGE C STRICT;

REVOKE ALL ON FUNCTION mark (integer)
FROM
    PUBLIC;
