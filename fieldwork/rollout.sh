#!/bin/sh
. /fieldwork/cluster.sh
sql "CREATE TABLE parcels(id integer PRIMARY KEY, grams int NOT NULL CHECK(grams>0));
INSERT INTO parcels SELECT n,n*10 FROM generate_series(1,25)n"
# Detect a blocked deployment without waiting indefinitely.
open_writer "BEGIN; SELECT id FROM parcels WHERE id=1;"
if psql -X -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "SET lock_timeout='250ms'; ALTER TABLE parcels ADD COLUMN kg numeric" 2> "$work/blocked"; then exit 1; fi
grep 55P03 "$work/blocked"
finish_writer 'COMMIT;'
sql "SET lock_timeout='1s'; ALTER TABLE parcels ADD COLUMN kg numeric;
CREATE FUNCTION sync_weight() RETURNS trigger LANGUAGE plpgsql AS \$\$
BEGIN NEW.kg=NEW.grams::numeric/1000; RETURN NEW; END \$\$;
CREATE TRIGGER sync BEFORE INSERT OR UPDATE ON parcels FOR EACH ROW EXECUTE FUNCTION sync_weight();
ALTER TABLE parcels ADD CONSTRAINT same_weight CHECK(kg IS NOT NULL AND kg*1000=grams) NOT VALID;"
batch="WITH b AS (SELECT id FROM parcels WHERE kg IS NULL ORDER BY id LIMIT 7 FOR UPDATE SKIP LOCKED)
UPDATE parcels p SET kg=p.grams::numeric/1000 FROM b WHERE p.id=b.id RETURNING p.id"
open_writer "BEGIN; UPDATE parcels SET grams=555 WHERE id=1; INSERT INTO parcels(id,grams) VALUES(26,300);"
for pass in 1 2 3 4; do sql "$batch"; done
[ "$(sql 'SELECT count(*) FROM parcels WHERE kg IS NULL')" = 1 ]
finish_writer 'COMMIT;'
sql "$batch"
sql "ALTER TABLE parcels VALIDATE CONSTRAINT same_weight"
sql "CREATE INDEX CONCURRENTLY parcels_kg ON parcels(kg)"
[ "$(sql 'SELECT count(*),sum(grams),sum(kg)*1000=4095 FROM parcels')" = '26|4095|t' ]
sql "SELECT conname,convalidated FROM pg_constraint WHERE conrelid='parcels'::regclass"
# Rehearse rollback while old readers can still use grams.
sql "BEGIN; DROP TRIGGER sync ON parcels; ALTER TABLE parcels DROP COLUMN kg; SELECT sum(grams) FROM parcels; ROLLBACK;"
[ "$(sql 'SELECT kg=0.555 FROM parcels WHERE id=1')" = t ]
echo 'Verified the old and new read paths, including a concurrent insert and update.'
