#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
sql "CREATE DATABASE dispatch TEMPLATE template0 ENCODING 'UTF8'"
export PGDATABASE=dispatch PGOPTIONS='-c statement_timeout=10s -c pg_trgm.word_similarity_threshold=0.6'
case "$site" in
    harbour) set -- market marker barcos ;;
    depot) set -- packer packet trenes ;;
esac
echo "Search $release $site $1 $2 $3"
psql -Xq -v ON_ERROR_STOP=1 -v noun="$1" -v noise="$2" -v plural="$3" << 'SQL'
CREATE EXTENSION pg_trgm;
CREATE TABLE notices(id int PRIMARY KEY, lang regconfig NOT NULL, body text NOT NULL);
INSERT INTO notices VALUES
    (2,'english','red ' || :'noun' || 's and red ' || :'noun'),
    (1,'english','the red ' || :'noun'),
    (3,'english','red and ' || :'noise'),
    (4,'english','red ' || :'noise'),
    (5,'spanish',:'plural' || ' de carga'),
    (6,'spanish',:'plural' || ' carga'),
    (7,'spanish','red ' || :'noun'),
    (8,'english',:'plural' || ' de carga');
INSERT INTO notices SELECT 100+i,'english','receipt ' || i FROM generate_series(1,3000) i;
CREATE TABLE original AS TABLE notices;
SQL
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
psql -Xq -v ON_ERROR_STOP=1 -v noun="$1" -v plural="$3" << 'SQL'
DO $corpus$
BEGIN
    IF EXISTS ((TABLE original EXCEPT ALL SELECT id,lang,body FROM notices)
        UNION ALL (SELECT id,lang,body FROM notices EXCEPT ALL TABLE original)) THEN
        RAISE EXCEPTION 'Keep the source notices unchanged';
    END IF;
END
$corpus$;
CREATE TEMP TABLE labels AS SELECT :'noun' AS noun, left(:'noun',-1) AS typo, :'plural' AS plural,
    CASE :'plural' WHEN 'barcos' THEN 'barco' ELSE 'tren' END AS singular;
SELECT lang,alias,token,dictionary,lexemes FROM notices, LATERAL ts_debug(lang,body)
WHERE id IN (2,5) AND alias <> 'blank' ORDER BY id,token;
SELECT id,body,doc FROM notices WHERE id<=8 ORDER BY id;
ANALYZE notices;
DO $indexes$
DECLARE
    probe record;
    idx regclass;
    index_name text;
    plan jsonb;
BEGIN
    SET LOCAL enable_seqscan=off;
    FOR probe IN SELECT * FROM (VALUES
        ('doc','tsvector_ops','doc @@ phraseto_tsquery(''english'', ''red'')'),
        ('body','gin_trgm_ops','body %> ''red''')
    ) x(col,opclass,predicate) LOOP
        SELECT i.indexrelid,c.relname INTO idx,index_name FROM pg_index i
        JOIN pg_class c ON c.oid=i.indexrelid
        JOIN pg_attribute a ON a.attrelid=i.indrelid AND a.attnum=i.indkey[0]
        JOIN pg_opclass o ON o.oid=i.indclass[0] JOIN pg_am m ON m.oid=o.opcmethod
        WHERE i.indrelid='notices'::regclass AND a.attname=probe.col AND i.indnatts=1
            AND i.indpred IS NULL AND m.amname='gin' AND o.opcname=probe.opclass;
        EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) SELECT id FROM notices WHERE ' || probe.predicate INTO plan;
        IF idx IS NULL OR plan#>>'{0,Plan,Plans,0,Index Name}' IS DISTINCT FROM index_name
           OR plan#>>'{0,Plan,Plans,0,Index Cond}' IS NULL THEN
            RAISE EXCEPTION 'Missing usable GIN index for %',probe.col;
        END IF;
        RAISE NOTICE '% bytes % condition %',probe.opclass,pg_relation_size(idx),plan#>>'{0,Plan,Plans,0,Index Cond}';
    END LOOP;
END
$indexes$;
DO $check$
DECLARE
    seed labels%ROWTYPE;
    phase text;
    relevant int[];
    fuzzy_hits int[];
    test record;
    query tsquery;
    hits int[];
    correct int;
    method text;
    result record;
BEGIN
    SELECT * INTO seed FROM labels;
    FOREACH phase IN ARRAY ARRAY['before','after'] LOOP
        IF phase='before' THEN
            relevant := ARRAY[2,1];
            fuzzy_hits := ARRAY[1,2,3,4];
        ELSE
            UPDATE notices SET body='red and ' || seed.noun WHERE id=3;
            UPDATE notices SET lang='spanish' WHERE id IN (1,8);
            relevant := ARRAY[2,3];
            fuzzy_hits := ARRAY[2,3,4];
        END IF;
        IF EXISTS (SELECT FROM notices WHERE doc IS DISTINCT FROM to_tsvector(lang,body)) THEN
            RAISE EXCEPTION 'Wrong % document vector',phase;
        END IF;
        hits := ARRAY(SELECT id FROM fuzzy('spanish',seed.plural) ORDER BY id);
        IF hits IS DISTINCT FROM (CASE phase WHEN 'before' THEN ARRAY[5,6] ELSE ARRAY[5,6,8] END) THEN
            RAISE EXCEPTION 'Check Spanish fuzzy hits for %, got %',seed.plural,hits;
        END IF;
        RAISE NOTICE '% trgm Spanish [%] hits %',phase,seed.plural,hits;
        FOR test IN SELECT * FROM (VALUES
            ('english'::regconfig, seed.noun, relevant),
            ('english', 'red ' || seed.noun, CASE phase WHEN 'before' THEN ARRAY[2,1] ELSE ARRAY[2] END),
            ('english', 'red and ' || seed.noun, CASE phase WHEN 'before' THEN '{}'::int[] ELSE ARRAY[3] END),
            ('english', 'the and', '{}'::int[]),
            ('english', seed.typo, '{}'::int[]),
            ('spanish', seed.singular || ' de carga', CASE phase WHEN 'before' THEN ARRAY[5] ELSE ARRAY[5,8] END),
            ('spanish', seed.singular || ' carga', ARRAY[6])
        ) AS probes(config,term,expected) LOOP
            query := phraseto_tsquery(test.config,test.term);
            hits := ARRAY[]::int[];
            FOR result IN SELECT * FROM lookup(test.config,test.term) LOOP
                hits := hits || result.id;
                IF NOT EXISTS (SELECT FROM notices WHERE id=result.id AND lang=test.config AND doc @@ query
                    AND result.score=ts_rank_cd(doc,query)
                    AND result.excerpt=ts_headline(lang,body,query,'HighlightAll=true')) THEN
                    RAISE EXCEPTION 'Check score, language and headline for % row %',test.term,result.id;
                END IF;
                RAISE NOTICE '% row % score % headline %',phase,result.id,result.score,result.excerpt;
            END LOOP;
            RAISE NOTICE '% % [%] query % ranked %',phase,test.config,test.term,query,hits;
            IF hits IS DISTINCT FROM test.expected THEN
                RAISE EXCEPTION 'Expected ranked IDs % for %',test.expected,test.term;
            END IF;
            IF test.term IN (seed.noun,seed.typo) THEN
                FOREACH method IN ARRAY ARRAY['fts','trgm'] LOOP
                    IF method='trgm' THEN
                        SELECT ARRAY(SELECT id FROM fuzzy(test.config,test.term) ORDER BY id) INTO hits;
                        IF hits IS DISTINCT FROM fuzzy_hits THEN
                            RAISE EXCEPTION 'Expected fuzzy IDs % for %, got %',fuzzy_hits,test.term,hits;
                        END IF;
                    END IF;
                    SELECT count(*) INTO correct FROM unnest(hits) id WHERE id=ANY(relevant);
                    RAISE NOTICE '% % [%] hits % relevant % precision %',phase,method,test.term,hits,correct,
                        coalesce(round(correct::numeric/nullif(cardinality(hits),0),3)::text,'undefined');
                END LOOP;
            END IF;
        END LOOP;
    END LOOP;
END
$check$;
SQL
echo "Verified $release $site search."
