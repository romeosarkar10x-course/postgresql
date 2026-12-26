\set ECHO none
\pset format unaligned
\pset tuples_only on
\set VERBOSITY sqlstate
SET client_min_messages = warning;
CREATE ROLE loader;
SET ROLE loader;
CREATE EXTENSION parcels;
RESET ROLE;
CREATE EXTENSION parcels VERSION '1.0';
CREATE TABLE manifest (qty parcels);
INSERT INTO manifest VALUES (7::parcels), ('2'), (NULL);
CREATE VIEW dispatch AS SELECT parcel_add(qty, '0') AS qty FROM manifest;
SELECT 'v1', extversion, (SELECT string_agg(qty::text, ', ' ORDER BY qty::text) FROM dispatch)
FROM pg_extension WHERE extname = 'parcels';
EXPLAIN (VERBOSE, COSTS OFF) TABLE dispatch;
ALTER EXTENSION parcels UPDATE TO '1.1';
EXPLAIN (VERBOSE, COSTS OFF) TABLE dispatch;
EXPLAIN (VERBOSE, COSTS OFF) SELECT parcel_add(qty, '1') FROM manifest;
SELECT 'upgraded', extversion, parcel_total(qty), count(*), count(qty)
FROM pg_extension CROSS JOIN dispatch WHERE extname = 'parcels' GROUP BY extversion;
SELECT '2'::parcels + '3'::parcels, parcel_total(qty) FROM manifest WHERE false;
SELECT '-1'::parcels;
SELECT (-1)::parcels;
SELECT '2147483647'::parcels + '1'::parcels;
SET ROLE loader;
SELECT full_boxes('9', 4);
RESET ROLE;
GRANT EXECUTE ON FUNCTION full_boxes(parcels, integer) TO loader;
SET ROLE loader;
DO $$
BEGIN
    FOR i IN 1..10 LOOP
        BEGIN
            PERFORM full_boxes('9', 0);
            RAISE EXCEPTION 'expected division by zero';
        EXCEPTION WHEN division_by_zero THEN
            NULL;
        END;
    END LOOP;
END
$$;
SELECT 'after SPI errors', full_boxes('9', 4), full_boxes('20', 4);
RESET ROLE;
DROP EXTENSION parcels RESTRICT;
SELECT 'still live', parcel_total(qty) FROM dispatch;
DROP VIEW dispatch;
ALTER TABLE manifest ALTER qty TYPE integer USING qty::text::integer;
DROP EXTENSION parcels RESTRICT;
SELECT 'removed', to_regtype('parcels') IS NULL, sum(qty) FROM manifest;
CREATE EXTENSION parcels;
SELECT 'fresh', extversion, full_boxes('9', 4) FROM pg_extension WHERE extname = 'parcels';
DROP EXTENSION parcels;
DROP ROLE loader;
