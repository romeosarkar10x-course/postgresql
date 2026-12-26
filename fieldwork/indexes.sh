#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
export PGOPTIONS='-c statement_timeout=20s -c max_parallel_workers_per_gather=0'
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
order=id
if [ "$site" = depot ]; then order='id * 7919 % 30000'; fi
sql "CREATE VIEW incoming AS
     SELECT id, point(id%200,id/200) AS location, ARRAY[id%1000,1000] AS flags
     FROM generate_series(1,30500) id;
     CREATE TABLE bare AS SELECT * FROM incoming WHERE id<=30000 ORDER BY $order"
for method in btree hash gist spgist gin brin; do
    sql "CREATE TABLE sample_$method AS TABLE bare"
done
sql "CREATE VIEW deliveries AS SELECT id%100 AS lane,id,'Crate'||id AS label,id%5=2 AS ready FROM incoming;
     CREATE TABLE unindexed AS SELECT * FROM deliveries WHERE id<=30000 ORDER BY $order"
for target in by_lane by_id folded queue; do
    sql "CREATE TABLE $target WITH (autovacuum_enabled=false) AS TABLE unindexed"
done
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
psql -Xq -v ON_ERROR_STOP=1 << 'SQL'
DO $check$
DECLARE
    test record;
    target text;
    idx text;
    query text;
    plan jsonb;
    path jsonb;
    expected integer[];
    actual integer[];
BEGIN
    IF EXISTS (SELECT FROM pg_index WHERE indrelid='bare'::regclass) THEN
        RAISE EXCEPTION 'Leave bare unindexed';
    END IF;
    ANALYZE bare;
    FOR test IN SELECT * FROM (VALUES
        ('btree','int4_ops','id BETWEEN 12000 AND 12019'),
        ('hash','int4_ops','id = 12017'),
        ('gist','point_ops','location <@ box ''(10,60),(14,63)'''),
        ('spgist','quad_point_ops','location <@ box ''(10,60),(14,63)'''),
        ('gin','array_ops','flags @> ARRAY[17]'),
        ('brin','int4_minmax_ops','id BETWEEN 12000 AND 12019')
    ) AS probes(method,opclass,predicate) LOOP
        target := 'sample_' || test.method;
        SELECT c.relname INTO idx FROM pg_index i
        JOIN pg_class c ON c.oid=i.indexrelid JOIN pg_am a ON a.oid=c.relam
        JOIN pg_opclass o ON o.oid=i.indclass[0]
        WHERE i.indrelid=target::regclass AND a.amname=test.method AND o.opcname=test.opclass
            AND i.indnatts=1 AND i.indpred IS NULL;
        IF idx IS NULL OR (SELECT count(*) FROM pg_index WHERE indrelid=target::regclass) <> 1 THEN
            RAISE EXCEPTION 'Expected one % index using % on %',test.method,test.opclass,target;
        END IF;
        EXECUTE 'ANALYZE ' || target;
        query := 'SELECT id FROM bare WHERE ' || test.predicate;
        EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) ' || query INTO plan;
        IF plan#>>'{0,Plan,Node Type}' <> 'Seq Scan' THEN
            RAISE EXCEPTION 'Expected sequential baseline';
        END IF;
        EXECUTE 'SELECT array_agg(id ORDER BY id) FROM (' || query || ') hits' INTO expected;
        query := 'SELECT id FROM ' || target || ' WHERE ' || test.predicate;
        EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) ' || query INTO plan;
        RAISE NOTICE '% planner %',test.method,plan#>>'{0,Plan,Node Type}';
        -- A dispersed heap can legitimately favor a scan. Inspect the candidate too.
        SET LOCAL enable_seqscan=off;
        EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' || query INTO plan;
        plan := plan#>'{0,Plan}';
        path := coalesce(plan#>'{Plans,0}',plan);
        IF path->>'Index Name' IS DISTINCT FROM idx OR path->>'Index Cond' IS NULL
            OR (path->>'Actual Loops')::int <> 1 THEN
            RAISE EXCEPTION 'Missing index condition on %',target;
        END IF;
        EXECUTE 'SELECT array_agg(id ORDER BY id) FROM (' || query || ') hits' INTO actual;
        SET LOCAL enable_seqscan=on;
        IF actual IS DISTINCT FROM expected OR expected IS NULL
            OR (plan->>'Actual Rows')::numeric <> cardinality(expected) THEN
            RAISE EXCEPTION 'Scan mismatch on %',target;
        END IF;
        RAISE NOTICE '% % % condition %',test.method,test.opclass,path->>'Node Type',path->>'Index Cond';
        RAISE NOTICE '% matched Seq Scan rows % recheck removals % lossy blocks %',test.method,
            cardinality(expected),coalesce(plan->>'Rows Removed by Index Recheck','0'),
            coalesce(plan->>'Lossy Heap Blocks','0');
    END LOOP;
END
$check$;
-- Bitmap scans lose key order. Compare candidate paths
-- with the same planner settings on every design and its unindexed copy.
\o /dev/null
SET enable_seqscan=off;
SET enable_bitmapscan=off;
CREATE FUNCTION pg_temp.probe(target text, suffix text, node text, expected_rows int,
                              phase text DEFAULT '') RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    query text;
    plan jsonb;
    expected text[];
    actual text[];
    source text;
    fetches int;
BEGIN
    FOREACH source IN ARRAY ARRAY['unindexed',target] LOOP
        query := 'SELECT ' || CASE WHEN target='queue' THEN 'label' ELSE 'id' END ||
                 ' FROM ' || source || ' ' || suffix;
        EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) ' || query INTO plan;
        plan := plan#>'{0,Plan}';
        IF plan->>'Node Type'='Limit' THEN plan := plan#>'{Plans,0}'; END IF;
        IF source='unindexed' THEN
            IF coalesce(plan#>>'{Plans,0,Node Type}',plan->>'Node Type') <> 'Seq Scan' THEN
                RAISE EXCEPTION 'Expected sequential baseline for %',query;
            END IF;
            EXECUTE 'SELECT ARRAY(' || query || ')::text[]' INTO expected;
        ELSE
            IF plan->>'Node Type' IS DISTINCT FROM node THEN
                RAISE EXCEPTION 'Expected % for %, got %',node,query,plan->>'Node Type';
            END IF;
            IF target='folded' AND node='Index Scan' AND plan->>'Index Cond' IS NULL THEN
                RAISE EXCEPTION 'Missing expression index condition on folded';
            END IF;
            EXECUTE 'SELECT ARRAY(' || query || ')::text[]' INTO actual;
            IF actual IS DISTINCT FROM expected OR cardinality(actual) <> expected_rows THEN
                RAISE EXCEPTION 'Scan mismatch on %',target;
            END IF;
            RAISE NOTICE '% % matched Seq Scan rows % condition %',target,node,expected_rows,
                coalesce(plan->>'Index Cond',plan->>'Filter',plan->>'Sort Key','none');
            IF phase <> '' THEN
                fetches := (plan->>'Heap Fetches')::int;
                IF fetches IS NULL OR (fetches>0) IS DISTINCT FROM (phase='updated') THEN
                    RAISE EXCEPTION 'Unexpected heap fetches % at %',fetches,phase;
                END IF;
                RAISE NOTICE '% heap fetches %',phase,fetches;
            END IF;
        END IF;
    END LOOP;
END
$$;
DO $design$
DECLARE
    target text;
    key_order text;
BEGIN
    FOREACH target IN ARRAY ARRAY['unindexed','by_lane','by_id','folded','queue'] LOOP
        EXECUTE 'ANALYZE ' || target;
        IF (SELECT count(*) FROM pg_index WHERE indrelid=target::regclass) <>
            (CASE WHEN target='unindexed' THEN 0 ELSE 1 END) THEN
            RAISE EXCEPTION 'Check index count on %',target;
        END IF;
    END LOOP;
    FOR target,key_order IN VALUES ('by_lane','1 2'),('by_id','2 1') LOOP
        IF NOT EXISTS (SELECT FROM pg_index WHERE indrelid=target::regclass
            AND indkey::text=key_order AND indnkeyatts=2 AND indpred IS NULL) THEN
            RAISE EXCEPTION 'Check key order on %',target;
        END IF;
    END LOOP;
    IF NOT EXISTS (SELECT FROM pg_index WHERE indrelid='queue'::regclass
        AND indisunique AND indkey::text='1 2 3' AND indnkeyatts=2 AND indpred IS NOT NULL) THEN
        RAISE EXCEPTION 'Expected partial unique keys and included label on queue';
    END IF;
END
$design$;
SELECT pg_temp.probe('by_lane','ORDER BY lane, id DESC LIMIT 20','Index Only Scan',20);
SELECT pg_temp.probe('by_id','ORDER BY lane, id DESC LIMIT 20','Sort',20);
SELECT pg_temp.probe('folded','WHERE lower(label) = ''crate17''','Index Scan',1);
SELECT pg_temp.probe('folded','WHERE label = ''Crate17''','Seq Scan',1);
SELECT pg_temp.probe('queue','WHERE lane=17 AND id=17','Seq Scan',1);
VACUUM (ANALYZE) queue;
\set lookup 'WHERE ready AND lane=17 AND id=17'
SELECT pg_temp.probe('queue',:'lookup','Index Only Scan',1,'vacuumed');
UPDATE queue SET label='Moved' WHERE id=17;
UPDATE unindexed SET label='Moved' WHERE id=17;
SELECT pg_temp.probe('queue',:'lookup','Index Only Scan',1,'updated');
VACUUM (INDEX_CLEANUP ON, DISABLE_PAGE_SKIPPING ON) queue;
SELECT pg_temp.probe('queue',:'lookup','Index Only Scan',1,'restored');
RESET enable_seqscan;
RESET enable_bitmapscan;
DO $cost$
DECLARE
    method_name text;
    target text;
    source text := 'incoming';
    size_bytes bigint;
    plan jsonb;
    baseline bigint;
    wal bigint;
BEGIN
    FOREACH method_name IN ARRAY ARRAY['bare','btree','hash','gist','spgist','gin','brin',
        'unindexed','by_lane','by_id','folded','queue'] LOOP
        IF method_name='unindexed' THEN source := 'deliveries'; END IF;
        target := CASE WHEN method_name='bare' OR source='deliveries' THEN method_name ELSE 'sample_' || method_name END;
        SELECT coalesce(sum(pg_relation_size(indexrelid)),0) INTO size_bytes
        FROM pg_index WHERE indrelid=target::regclass;
        EXECUTE 'EXPLAIN (ANALYZE, WAL, FORMAT JSON) INSERT INTO ' || target ||
            ' SELECT * FROM ' || source || ' WHERE id>30000' INTO plan;
        wal := (plan#>>'{0,Plan,WAL Bytes}')::bigint;
        IF coalesce(wal,0)<=0 OR (plan#>>'{0,Plan,Plans,0,Actual Rows}')::numeric <> 500 THEN
            RAISE EXCEPTION 'Missing write evidence on %',target;
        END IF;
        IF method_name IN ('bare','unindexed') THEN baseline := wal; END IF;
        RAISE NOTICE '% index bytes % insert WAL bytes % delta %',method_name,size_bytes,wal,wal-baseline;
    END LOOP;
END
$cost$;
DO $conflict$
DECLARE
    crate int;
BEGIN
    FOREACH crate IN ARRAY ARRAY[17,30002] LOOP
        BEGIN
            INSERT INTO queue VALUES (crate%100,crate,'Other',true);
            RAISE EXCEPTION 'Accepted duplicate ready key for crate %',crate;
        EXCEPTION WHEN unique_violation THEN
            RAISE NOTICE 'Rejected duplicate ready key with different payload for crate %',crate;
        END;
    END LOOP;
    INSERT INTO queue VALUES (17,17,'Other',false),(18,17,'Other',true);
    RAISE NOTICE 'Accepted inactive duplicate and different lane';
END
$conflict$;
SQL
echo "Verified $release $site indexes."
