#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
export PGOPTIONS='-c statement_timeout=10s'
case "$site" in
    harbour) set -- tea 2 ;;
    depot) set -- rice 7 ;;
esac
echo "JSON $release $site SKU $1 units $2"
psql -Xq -v ON_ERROR_STOP=1 -v sku="$1" -v units="$2" << 'SQL'
CREATE TABLE shipments(id int PRIMARY KEY, raw json NOT NULL, doc jsonb NOT NULL);
CREATE TABLE headers(id int PRIMARY KEY, has_note boolean NOT NULL, note text);
CREATE TABLE items(id int REFERENCES headers, pos int, sku text NOT NULL, units int NOT NULL CHECK (units>0),
                   PRIMARY KEY(id,pos));
INSERT INTO headers VALUES (1,false,NULL),(2,true,NULL),(3,true,'null'),(4,true,'fragile'),(5,false,NULL);
INSERT INTO items VALUES
    (1,1,'salt',1),(1,2,:'sku',:units),(2,1,:'sku',1),(2,2,'salt',:units),
    (3,1,:'sku',:units),(4,1,'salt',1),(4,2,'salt',1);
INSERT INTO headers SELECT i,false,NULL FROM generate_series(101,3100) i;
INSERT INTO items SELECT id,1,'box-'||id,1 FROM headers WHERE id>100;
WITH payloads AS (
    SELECT id, json_build_object('items',coalesce(
        (SELECT json_agg(json_build_object('sku',sku,'units',units) ORDER BY pos)
         FROM items i WHERE i.id=h.id),'[]'))::jsonb ||
        CASE WHEN has_note THEN jsonb_build_object('note',note) ELSE '{}'::jsonb END AS body
    FROM headers h
)
INSERT INTO shipments SELECT id,body::json,body FROM payloads;
CREATE TABLE original AS SELECT id,raw::text AS receipt FROM shipments;
SELECT source,source::jsonb AS normalized,source::text IS JSON WITH UNIQUE KEYS AS unique_keys
FROM (VALUES ('{ "sku":"old", "sku":"new" }'::json)) x(source);
SQL
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
psql -Xq -v ON_ERROR_STOP=1 -v sku="$1" -v units="$2" << 'SQL'
CREATE TEMP TABLE target AS SELECT :'sku' AS sku,:units AS units;
CREATE TEMP VIEW expected AS
    SELECT id,pos,sku,units,CASE WHEN NOT has_note THEN 'absent' WHEN note IS NULL THEN 'null'
                                ELSE 'value' END AS state, note
    FROM headers JOIN items USING(id);
DO $validate$
DECLARE
    bad jsonb;
BEGIN
    IF EXISTS ((TABLE original EXCEPT ALL SELECT id,raw::text FROM shipments)
        UNION ALL (SELECT id,raw::text FROM shipments EXCEPT ALL TABLE original)) THEN
        RAISE EXCEPTION 'Keep the original receipts intact';
    END IF;
    FOREACH bad IN ARRAY ARRAY['{}','{"items":null}','{"items":{}}','{"items":"[]"}']::jsonb[] LOOP
        BEGIN
            INSERT INTO shipments VALUES (0,bad::json,bad);
            RAISE EXCEPTION 'Accepted invalid items in %',bad;
        EXCEPTION WHEN check_violation THEN
            RAISE NOTICE 'Rejected % with %',bad,SQLSTATE;
        END;
    END LOOP;
    INSERT INTO shipments VALUES (0,'{"items":[]}','{"items":[]}');
    DELETE FROM shipments WHERE id=0;
END
$validate$;
ANALYZE shipments;
DO $compare$
DECLARE
    t target%ROWTYPE;
    phase text;
    wanted int[];
    hits int[];
    op text;
    predicate text;
    plan jsonb;
    probe text;
    route text;
BEGIN
    SELECT * INTO t FROM target;
    probe := format('{"items":[{"sku":"%s","units":%s}]}',t.sku,t.units);
    route := format('$.items[*] ? (@.sku == "%s" && @.units == %s)',t.sku,t.units);
    FOREACH phase IN ARRAY ARRAY['before','after'] LOOP
        IF phase='after' THEN
            UPDATE shipments SET doc=revise(doc,2,1) WHERE id=1;
            UPDATE shipments SET doc=revise(doc,1,t.units) WHERE id=2;
            UPDATE items SET units=1 WHERE id=1 AND pos=2;
            UPDATE items SET units=t.units WHERE id=2 AND pos=1;
        END IF;
        IF EXISTS (SELECT FROM shipments FULL JOIN headers USING(id)
                   WHERE shipments.id IS NULL OR headers.id IS NULL OR doc IS DISTINCT FROM
                   CASE WHEN phase='after' AND id=1 THEN jsonb_set(raw::jsonb,'{items,1,units}','1')
                        WHEN phase='after' AND id=2 THEN jsonb_set(raw::jsonb,'{items,0,units}',to_jsonb(t.units))
                        ELSE raw::jsonb END) THEN
            RAISE EXCEPTION 'Unexpected document change %',phase;
        END IF;
        IF EXISTS ((TABLE expected EXCEPT ALL TABLE unpacked) UNION ALL (TABLE unpacked EXCEPT ALL TABLE expected)) THEN
            RAISE EXCEPTION 'Check % line positions, quantities and note states',phase;
        END IF;
        SELECT ARRAY(SELECT DISTINCT id FROM items WHERE sku=t.sku AND units=t.units ORDER BY id) INTO wanted;
        RAISE NOTICE '% relational IDs % lines %',phase,wanted,
            (SELECT json_agg(u ORDER BY id,pos) FROM unpacked u WHERE id<=5);
        FOREACH op IN ARRAY ARRAY['jsonb_ops','jsonb_path_ops'] LOOP
            EXECUTE format('CREATE INDEX trial ON shipments USING gin(doc %I)',op);
            SET LOCAL enable_seqscan=off;
            FOREACH predicate IN ARRAY ARRAY[format('doc @> %L',probe),format('doc @? %L',route)] LOOP
                EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) SELECT id FROM shipments WHERE '||predicate INTO plan;
                EXECUTE 'SELECT ARRAY(SELECT id FROM shipments WHERE '||predicate||' ORDER BY id)' INTO hits;
                IF hits IS DISTINCT FROM wanted OR plan#>>'{0,Plan,Plans,0,Index Name}' IS DISTINCT FROM 'trial'
                   OR plan#>>'{0,Plan,Plans,0,Index Cond}' IS NULL
                   OR (plan#>>'{0,Plan,Actual Rows}')::numeric <> cardinality(wanted) THEN
                    RAISE EXCEPTION 'Check % probe % against %',op,predicate,wanted;
                END IF;
                RAISE NOTICE '% % bytes % hits % rechecks removed % condition %',phase,op,
                    pg_relation_size('trial'),hits,plan#>>'{0,Plan,Rows Removed by Index Recheck}',
                    plan#>>'{0,Plan,Plans,0,Index Cond}';
            END LOOP;
            EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) SELECT id FROM shipments WHERE doc ? ''note''' INTO plan;
            RAISE NOTICE '% % existence % rows %',phase,op,plan#>>'{0,Plan,Node Type}',plan#>>'{0,Plan,Actual Rows}';
            DROP INDEX trial;
        END LOOP;
    END LOOP;
    INSERT INTO shipments VALUES (0,'{"items":[]}',
        '{"items":[{"sku":"oil","units":3}],"note":"late"}');
    IF (SELECT count(*) FROM unpacked WHERE id=0) <> 1 OR NOT EXISTS
       (SELECT FROM unpacked WHERE id=0 AND pos=1 AND sku='oil' AND units=3 AND state='value' AND note='late') THEN
        RAISE EXCEPTION 'Read the new line from doc';
    END IF;
    DELETE FROM shipments WHERE id=0;
END
$compare$;
SQL
echo "Verified $release $site JSON."
