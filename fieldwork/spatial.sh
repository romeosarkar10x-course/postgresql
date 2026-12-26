#!/bin/sh
set -eu
lab_major=${1%%.*}
# A relocated copy lets CREATE EXTENSION use its ordinary control and library paths.
cd /runtime
mkdir -p usr/lib/postgresql usr/share/postgresql
cp -r "/usr/lib/postgresql/$lab_major" usr/lib/postgresql/
cp -rL "/usr/share/postgresql/$lab_major" usr/share/postgresql/
for package in /packages/*.deb; do dpkg-deb -x "$package" .; done
cd "usr/share/postgresql/$lab_major/extension"
ln -s postgis-3.control postgis.control
export PATH="/runtime/usr/lib/postgresql/$lab_major/bin:$PATH"
export LD_LIBRARY_PATH=/runtime/usr/lib/x86_64-linux-gnu PROJ_DATA=/runtime/usr/share/proj
cd /tmp
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$1" ]
case "$3" in
    standard) ms=20 bytes=8388608 ;;
    rush) ms=0.001 bytes=8388608 ;;
    compact) ms=20 bytes=65536 ;;
esac
psql -XAtq -v result="$work/result" -v ON_ERROR_STOP=1 -v ef="$2" -v ms="$ms" -v bytes="$bytes" << 'SQL'
CREATE EXTENSION postgis VERSION '3.7.1';
CREATE EXTENSION vector VERSION '0.8.7';
SELECT postgis_full_version();
CREATE TABLE docks(id int PRIMARY KEY, location geography(Point,4326) NOT NULL);
INSERT INTO docks VALUES (1,ST_Point(10.01,60,4326)), (2,ST_Point(10.02,60,4326));
INSERT INTO docks SELECT i,ST_Point(i/1000.0,40,4326) FROM generate_series(3,10002) i;
CREATE INDEX dock_radius ON docks USING gist(location);
ANALYZE docks;
DO $$
DECLARE
    origin geometry := ST_Point(10,60,4326);
    nearby geometry := ST_Point(10.01,60,4326);
    projected geometry := ST_Transform(nearby,3857);
    metres float := ST_Distance(origin::geography,nearby::geography);
    planar float := ST_Distance(ST_Transform(origin,3857),projected);
    plan jsonb;
    ids int[];
BEGIN
    IF ST_SRID(projected) <> 3857 OR ST_Distance(nearby,ST_Transform(projected,4326)) > 1e-9
       OR abs(ST_Distance(origin,nearby)-0.01) > 1e-9 OR abs(metres-558) > 0.1
       OR abs(planar-1113.19) > 0.1 THEN
        RAISE EXCEPTION 'Check longitude, latitude, SRID and units';
    END IF;
    BEGIN
        PERFORM ST_Distance(origin,projected);
        RAISE EXCEPTION 'Mixed SRIDs accepted';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM NOT LIKE '%mixed SRID%' THEN RAISE; END IF;
    END;
    SELECT array_agg(id ORDER BY id) INTO ids FROM docks
        WHERE ST_DWithin(location,origin::geography,1000);
    EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) SELECT id FROM docks
        WHERE ST_DWithin(location,$1,1000)' INTO plan USING origin::geography;
    IF ids IS DISTINCT FROM ARRAY[1] OR NOT jsonb_path_exists(plan,
        '$.** ? (@."Index Name" == "dock_radius" && @."Actual Loops" > 0 && @."Actual Rows" > 0)') THEN
        RAISE EXCEPTION 'Radius mismatch or missing GiST scan % %',ids,plan;
    END IF;
    RAISE NOTICE '4326 degrees=0.01 geography_m=% 3857_m=% mixed=rejected index=dock_radius ids=%',
        round(metres::numeric,2),round(planar::numeric,2),ids;
END $$;

SET max_parallel_maintenance_workers=0;
CREATE TABLE products(id int PRIMARY KEY, embedding vector(16) NOT NULL);
SELECT setseed(0.42);
INSERT INTO products SELECT i, array_agg(random() ORDER BY j)::vector
    FROM generate_series(1,6020) i CROSS JOIN generate_series(1,16) j GROUP BY i ORDER BY i;
CREATE TEMP TABLE queries AS SELECT * FROM products WHERE id>6000;
DELETE FROM products WHERE id>6000;
ANALYZE products;
CREATE TEMP TABLE samples(method text, probe int, ids int[], ms numeric, PRIMARY KEY(method,probe));
CREATE PROCEDURE measure(method text) LANGUAGE plpgsql AS $$
DECLARE
    q record;
    query text;
    plan jsonb;
    found int[];
    started timestamptz;
BEGIN
    FOR q IN SELECT * FROM queries ORDER BY id LOOP
        query := format('SELECT ARRAY(SELECT id FROM products ORDER BY embedding <-> %L::vector LIMIT 10)',
                        q.embedding);
        EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) ' || query INTO plan;
        IF method='exact' AND NOT jsonb_path_exists(plan,
            '$.** ? (@."Node Type" == "Seq Scan" && @."Actual Rows" == 6000 && @."Actual Loops" == 1)')
           OR method='hnsw' AND NOT jsonb_path_exists(plan,
            '$.** ? (@."Index Name" == "product_l2" && @."Actual Loops" == 1 && @."Actual Rows" > 0)') THEN
            RAISE EXCEPTION 'Unexpected % path %',method,plan;
        END IF;
        started := clock_timestamp();
        EXECUTE query INTO found;
        INSERT INTO samples VALUES(method,q.id,found,1000*extract(epoch FROM clock_timestamp()-started));
    END LOOP;
END $$;
CALL measure('exact');
CREATE INDEX product_l2 ON products USING hnsw(embedding vector_l2_ops);
SET hnsw.ef_search=:ef;
CALL measure('hnsw');
SELECT method, count(*), min(cardinality(ids)), percentile_disc(0.95) WITHIN GROUP (ORDER BY ms)
    FROM samples GROUP BY method ORDER BY method;
WITH results AS (
    SELECT a.ms, (SELECT count(*) FROM (SELECT unnest(a.ids) INTERSECT SELECT unnest(e.ids)) hits) AS matched
    FROM samples a JOIN samples e USING (probe) WHERE a.method='hnsw' AND e.method='exact'
)
SELECT sum(matched)/200.0 AS recall, percentile_disc(0.95) WITHIN GROUP (ORDER BY ms) AS latency,
       pg_relation_size('product_l2') AS storage FROM results HAVING count(*)=20
\gset
\echo ef=:ef recall=:recall p95_ms=:latency index_bytes=:storage
SELECT :recall >= 0.95 AS quality, :latency <= :ms AS speed, :storage <= :bytes AS space
\gset
\echo recall_ok=:quality latency_ok=:speed storage_ok=:space
\o :result
SELECT :'quality'::boolean AND :'speed'::boolean AND :'space'::boolean;
SQL
[ "$(cat "$work/result")" = t ] || exit 1
echo "Verified $1 ef=$2 budget=$3."
