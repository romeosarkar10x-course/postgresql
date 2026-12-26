#!/bin/sh
release=${1:-17.12}
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "Parcel rollout on $release"
rows=${DRILL_ROWS:-25}
case "$rows" in
    0* | *[!0-9]*) exit 2 ;;
esac
[ "$rows" -ge 16 ] && [ "$rows" -le 10000 ] || exit 2
export PGOPTIONS='-c lock_timeout=1s -c statement_timeout=15s'

expect_error() {
    if psql -Xq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$2" 2> "$work/error"; then
        echo "Expected SQLSTATE $1" >&2
        exit 1
    fi
    grep "ERROR:  $1:" "$work/error"
}
probe() {
    echo "$1: application read and statement latency"
    psql -XAtq -v ON_ERROR_STOP=1 -c '\timing on' -c "$2"
    target=$(sql 'SELECT pg_current_wal_flush_lsn()')
    lag=$(PGPORT=5433 sql "SELECT greatest(0,pg_wal_lsn_diff('$target',pg_last_wal_replay_lsn()))")
    echo "$1: standby bytes behind $target = $lag"
}
catch_up() {
    sql 'CHECKPOINT'
    target=$(sql 'SELECT pg_current_wal_flush_lsn()')
    PGPORT=5433 await_sql "SELECT pg_last_wal_replay_lsn()>='$target'"
    echo "Standby replayed through $target"
}

echo "Starting with $rows parcels"
sql "CREATE TABLE parcels(id integer PRIMARY KEY, grams int NOT NULL CHECK(grams>0));
INSERT INTO parcels SELECT n,n*10 FROM generate_series(1,$rows)n"
pg_basebackup -D "$work/standby" -X stream -R --checkpoint=fast
pg_ctl -D "$work/standby" -o "-p 5433" -l "$work/replica" -w start
await_sql "SELECT EXISTS(SELECT FROM pg_stat_replication WHERE state='streaming')"
old_read='SELECT sum(grams) FROM parcels'
new_read='SELECT sum(kg) FROM parcels'
probe baseline "$old_read"

open_writer "BEGIN; SELECT grams FROM parcels WHERE id=1;"
expect_error 55P03 "SET lock_timeout='250ms'; ALTER TABLE parcels ADD COLUMN kg numeric"
finish_writer 'COMMIT;'
# Either client can write its own unit. Reject conflicting or lossy conversions.
sql 'ALTER TABLE parcels ADD COLUMN kg numeric;
CREATE FUNCTION sync_weight() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.kg IS NULL OR (TG_OP = '\''UPDATE'\'' AND NEW.kg IS NOT DISTINCT FROM OLD.kg) THEN
        NEW.kg=NEW.grams::numeric/1000;
    ELSIF NEW.grams IS NULL OR (TG_OP = '\''UPDATE'\'' AND NEW.grams = OLD.grams) THEN
        NEW.grams=NEW.kg*1000;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER sync BEFORE INSERT OR UPDATE ON parcels FOR EACH ROW EXECUTE FUNCTION sync_weight();
ALTER TABLE parcels ADD CONSTRAINT same_weight CHECK(kg IS NOT NULL AND kg*1000=grams) NOT VALID;
ALTER TABLE parcels ADD CONSTRAINT valid_kg CHECK(kg>0 AND kg*1000=trunc(kg*1000) AND kg<=2147483.647) NOT VALID;'
expect_error 23514 "INSERT INTO parcels VALUES(0,1,0.002)"
expect_error 23514 "INSERT INTO parcels(id,kg) VALUES(0,0.0025)"

PGPORT=5433 sql 'SELECT pg_wal_replay_pause()'
PGPORT=5433 await_sql "SELECT pg_get_wal_replay_pause_state()='paused'"
open_writer "BEGIN; UPDATE parcels SET grams=555 WHERE id=1; INSERT INTO parcels(id,grams) VALUES($rows+1,300);"
fallback='SELECT sum(coalesce(kg,grams::numeric/1000)) FROM parcels'
PGAPPNAME=v2 probe mixed "$fallback"
PGAPPNAME=v2 sql "UPDATE parcels SET kg=0.777 WHERE id=2; INSERT INTO parcels(id,kg) VALUES($rows+2,0.300)"
[ "$(sql 'SELECT grams FROM parcels WHERE id=2')" = 777 ]

batch="WITH b AS (SELECT id FROM parcels WHERE kg IS NULL ORDER BY id LIMIT 7 FOR UPDATE SKIP LOCKED),
changed AS (UPDATE parcels p SET kg=p.grams::numeric/1000 FROM b WHERE p.id=b.id RETURNING p.id)
SELECT count(*) FROM changed"
remaining='SELECT count(*) FROM parcels WHERE kg IS NULL'
[ "$(sql "$batch")" = 7 ]
before=$(sql "$remaining")
# A timeout aborts the entire second transaction, including its updates.
PGOPTIONS="$PGOPTIONS -c statement_timeout=250ms" expect_error 57014 "BEGIN; $batch; SELECT pg_sleep(2); COMMIT;"
[ "$(sql "$remaining")" = "$before" ]
echo "Interrupted batch rolled back. $before rows still missing kg."
while [ "$(sql "$batch")" -gt 0 ]; do :; done
[ "$(sql "$remaining")" = 1 ]
echo 'Empty batch with one locked row remaining'
finish_writer 'COMMIT;'
[ "$(sql "$batch")" = 0 ]
[ "$(sql "$remaining")" = 0 ]
probe backfilled "$new_read"
[ "$lag" -gt 0 ]
PGPORT=5433 sql 'SELECT pg_wal_replay_resume()'
catch_up

sql 'ALTER TABLE parcels VALIDATE CONSTRAINT same_weight;
ALTER TABLE parcels VALIDATE CONSTRAINT valid_kg'
# Two parcels weigh 300 g. A unique index was a deployment mistake.
expect_error 23505 'CREATE UNIQUE INDEX CONCURRENTLY parcels_kg ON parcels(kg)'
index_state="SELECT indisvalid,indisunique FROM pg_index WHERE indexrelid='parcels_kg'::regclass"
[ "$(sql "$index_state")" = 'f|t' ]
echo 'Invalid unique index detected. Rebuilding for lookup only.'
sql 'DROP INDEX CONCURRENTLY parcels_kg'
sql 'CREATE INDEX CONCURRENTLY parcels_kg ON parcels(kg)'
[ "$(sql "$index_state")" = 't|f' ]

# Leave one v2 request in flight while the router sends fresh requests to v1.
sql 'CREATE ROLE v1 LOGIN; CREATE ROLE v2 LOGIN;
GRANT SELECT(id,grams), UPDATE(grams) ON parcels TO v1;
GRANT SELECT(id,kg), UPDATE(kg), INSERT(id,kg) ON parcels TO v2'
kg=0.444
if [ "${2:-normal}" = wrong-unit ]; then kg=444; fi
PGUSER=v2 open_writer "BEGIN ISOLATION LEVEL READ COMMITTED;
UPDATE parcels SET kg=$kg WHERE id=4 RETURNING kg;"
await_sql "SELECT EXISTS(SELECT FROM pg_stat_activity WHERE usename='v2'
    AND state='idle in transaction' AND query LIKE 'UPDATE parcels SET kg=%' AND backend_xid IS NOT NULL)"
[ "$(PGUSER=v1 sql 'SELECT grams FROM parcels WHERE id=4')" = 40 ]
echo 'Rollback started with a v2 update in flight. v1 still reads 40 g.'
[ "$(PGUSER=v1 sql "SELECT grams FROM parcels WHERE id=$rows+2")" = 300 ]
PGUSER=v1 sql 'UPDATE parcels SET grams=888 WHERE id=3'
PGUSER=v1 probe rollback "$old_read"
finish_writer 'SELECT kg=0.888 FROM parcels WHERE id=3; COMMIT;'
[ "$(tail -1 "$work/writer.log")" = t ]
echo 'Drained v2 after it read the committed v1 correction of 888 g.'
if [ "$(PGUSER=v1 sql 'SELECT grams FROM parcels WHERE id=4')" != 444 ]; then
    echo 'Contraction blocked. v1 expected 444 g from the drained v2 write.' >&2
    exit 1
fi
echo 'v1 read 444 g after commit. Redeploying v2.'
[ "$(PGUSER=v2 sql 'SELECT kg=0.888 FROM parcels WHERE id=3')" = t ]
PGUSER=v2 sql 'UPDATE parcels SET kg=0.666 WHERE id=5'
fixture="SELECT n AS id, CASE n WHEN 1 THEN 555 WHEN 2 THEN 777 WHEN 3 THEN 888
WHEN 4 THEN 444 WHEN 5 THEN 666 WHEN $rows+1 THEN 300 WHEN $rows+2 THEN 300 ELSE n*10 END AS weight
FROM generate_series(1,$rows+2)n"
compare="FULL JOIN parcels USING(id) WHERE weight IS DISTINCT FROM kg*1000"
expected="SELECT count(*) FROM ($fixture) e $compare"
catch_up
for port in 5432 5433; do
    [ "$(PGPORT=$port PGUSER=v1 sql "SELECT count(*) FROM ($fixture) e FULL JOIN parcels USING(id)
        WHERE weight IS DISTINCT FROM grams")" = 0 ]
    [ "$(PGPORT=$port PGUSER=v2 sql "$expected")" = 0 ]
    echo "v1 and v2 verified $((rows + 2)) parcel weights on port $port."
done
echo 'Both units match all expected writes on primary and standby. Retiring v1.'
sql 'DROP TRIGGER sync ON parcels; DROP FUNCTION sync_weight();
ALTER TABLE parcels ALTER COLUMN kg SET NOT NULL, DROP COLUMN grams'
PGUSER=v1 expect_error 42703 "$old_read"
expect_error 23514 'INSERT INTO parcels VALUES(0,-1)'
PGUSER=v2 sql 'INSERT INTO parcels(id,kg) VALUES(0,0.123)'
PGUSER=v2 probe contracted "$new_read"
catch_up
for port in 5432 5433; do
    [ "$(PGPORT=$port sql "SELECT count(*) FROM ($fixture UNION ALL SELECT 0,123) e $compare")" = 0 ]
done
echo "Verified $((rows + 3)) parcels on both servers."
