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
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
psql -Xq -v ON_ERROR_STOP=1 << 'SQL'
DO $check$
DECLARE
    test record;
    method_name text;
    target text;
    idx text;
    size_bytes bigint;
    query text;
    plan jsonb;
    path jsonb;
    expected integer[];
    actual integer[];
    baseline bigint;
    wal bigint;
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
    FOREACH method_name IN ARRAY ARRAY['bare','btree','hash','gist','spgist','gin','brin'] LOOP
        target := CASE WHEN method_name='bare' THEN 'bare' ELSE 'sample_' || method_name END;
        SELECT coalesce(sum(pg_relation_size(indexrelid)),0) INTO size_bytes
        FROM pg_index WHERE indrelid=target::regclass;
        EXECUTE 'EXPLAIN (ANALYZE, WAL, FORMAT JSON) INSERT INTO ' || target ||
            ' SELECT * FROM incoming WHERE id>30000' INTO plan;
        wal := (plan#>>'{0,Plan,WAL Bytes}')::bigint;
        IF coalesce(wal,0)<=0 OR (plan#>>'{0,Plan,Plans,0,Actual Rows}')::numeric <> 500 THEN
            RAISE EXCEPTION 'Missing write evidence on %',target;
        END IF;
        IF method_name='bare' THEN baseline := wal; END IF;
        RAISE NOTICE '% index bytes % insert WAL bytes % delta %',method_name,size_bytes,wal,wal-baseline;
    END LOOP;
END
$check$;
SQL
echo "Verified $release $site indexes."
