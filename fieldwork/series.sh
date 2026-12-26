#!/bin/sh
set -eu
lab_major=${1%%.*}
cd /runtime
mkdir -p usr/lib/postgresql usr/share/postgresql
cp -r "/usr/lib/postgresql/$lab_major" usr/lib/postgresql/
cp -rL "/usr/share/postgresql/$lab_major" usr/share/postgresql/
dpkg-deb -x /packages/*.deb .
export PATH="/runtime/usr/lib/postgresql/$lab_major/bin:$PATH"
cd /tmp
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$1" ]
createdb -T template0 -E UTF8 meters
export PGDATABASE=meters PGCLIENTENCODING=UTF8
cat >> "$cluster/postgresql.conf" << 'CONF'
shared_preload_libraries = 'pg_cron'
cron.database_name = 'meters'
cron.use_background_workers = on
timezone = 'UTC'
CONF
pg_ctl -D "$cluster" -l "$work/log" -w restart > /dev/null
verify_copy
psql -XAtq -v ON_ERROR_STOP=1 << 'SQL'
CREATE EXTENSION pg_cron;
CREATE TABLE readings(
    observed timestamptz PRIMARY KEY, watts int NOT NULL, note text NOT NULL, meta jsonb NOT NULL
) PARTITION BY RANGE(observed);
CREATE TABLE day1 PARTITION OF readings FOR VALUES FROM ('2026-01-01') TO ('2026-01-02');
INSERT INTO readings VALUES
    ('2026-01-01 21:15',10,'Café 東京 alert','{"site":"北","tags":[1,true]}'),
    ('2026-01-01 23:15',20,'Étage calme','{"site":"南"}');
CREATE TABLE hourly(source text, bucket timestamptz, samples int, total bigint, PRIMARY KEY(source,bucket));
CREATE FUNCTION refresh_hours(worker text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    IF NOT pg_try_advisory_xact_lock(hashtext(worker)) THEN RETURN 'busy'; END IF;
    INSERT INTO hourly
        SELECT worker, slot, count(observed), sum(watts)
        FROM generate_series('2026-01-01 21:00'::timestamptz,'2026-01-02 00:00','1 hour') slot
        LEFT JOIN readings ON observed >= slot AND observed < slot + interval '1 hour'
        GROUP BY slot
        ON CONFLICT (source,bucket) DO UPDATE SET samples=excluded.samples,total=excluded.total;
    RETURN 'refreshed';
END $$;
SELECT cron.schedule('meters','1 second',$job$SELECT refresh_hours('cron')$job$);
SQL
external_tick() { sql "SELECT refresh_hours('external')"; }
check_hours() {
    summary=$(sql "SELECT source,string_agg(samples||'/'||coalesce(total::text,'-'),',' ORDER BY bucket)
        FROM hourly GROUP BY source ORDER BY source")
    echo "$summary"
    [ "$summary" = "cron|$1
external|$1" ]
}
[ "$(external_tick)" = refreshed ]
await_sql "SELECT count(*)=4 FROM hourly WHERE source='cron'"
check_hours '1/10,0/-,1/20,0/-'
await_sql "SELECT EXISTS (SELECT FROM cron.job_run_details WHERE status='succeeded')"
pg_ctl -D "$cluster" -m fast -w stop > /dev/null
for tick in 1 2; do
    sleep 1
    if external_tick 2> "$work/miss"; then exit 1; fi
    grep -q 'No such file or directory' "$work/miss"
    echo "External tick $tick missed"
done
pg_ctl -D "$cluster" -l "$work/log" -w start > /dev/null
verify_copy
sql "CREATE TABLE day2 PARTITION OF readings FOR VALUES FROM ('2026-01-02') TO ('2026-01-03');
    INSERT INTO readings VALUES
        ('2026-01-02 00:00',0,'quiet','{}'),
        ('2026-01-01 21:45',7,'Late ALERT 雨','{\"site\":\"北\",\"late\":true}')"
# Hold both first calls past another tick. Each source owns its own rollup.
open_writer 'BEGIN; LOCK TABLE readings IN ACCESS EXCLUSIVE MODE;'
await_sql "SELECT count(*)=1 FROM pg_locks WHERE relation='readings'::regclass
    AND mode='AccessExclusiveLock' AND granted"
external_tick > "$work/first" &
first=$!
blocked="SELECT count(*) FROM pg_locks WHERE relation='readings'::regclass AND NOT granted"
await_sql "SELECT ($blocked)=2"
sleep 2
[ "$(external_tick)" = busy ]
[ "$(sql "$blocked")" = 2 ]
[ "$(sql "SELECT count(*) FROM cron.job_run_details WHERE status='running'")" = 1 ]
echo 'Overlapping ticks: cron=one running external=busy'
finish_writer 'COMMIT;'
wait "$first"
[ "$(cat "$work/first")" = refreshed ]
[ "$(external_tick)" = refreshed ]
await_sql "SELECT count(*)>=2 FROM cron.job_run_details
    WHERE status='succeeded' AND start_time>=pg_postmaster_start_time()"
[ "$(sql "SELECT cron.unschedule('meters')")" = t ]
[ "$(sql "SELECT min(start_time) FILTER (WHERE start_time>=pg_postmaster_start_time())
    - max(end_time) FILTER (WHERE end_time<pg_postmaster_start_time()) >= interval '2 seconds'
    FROM cron.job_run_details WHERE status='succeeded'")" = t ]
echo 'Cron history: at least two seconds between successful runs across outage'
await_sql "SELECT NOT EXISTS (SELECT FROM cron.job_run_details WHERE status IN ('starting','running'))"
[ "$(sql "WITH runs AS (SELECT start_time,lag(end_time) OVER (ORDER BY runid) AS previous
    FROM cron.job_run_details WHERE status='succeeded' AND start_time>=pg_postmaster_start_time())
    SELECT bool_and(start_time>=previous) FROM runs")" = t ]
echo 'After restart: cron serialized successive runs, external retry refreshed'
check_hours '2/17,0/-,1/20,1/0'

# Freeze the old day before exporting. Keep the archive outside the database.
sql 'ALTER TABLE readings DETACH PARTITION day1'
snapshot() {
    sql "SELECT observed,watts,encode(convert_to(note,'UTF8'),'hex'),meta,
        to_tsvector('simple',note) @@ to_tsquery('simple','alert') FROM day1 ORDER BY observed"
}
snapshot > "$work/before"
pg_dump -Fc -t public.day1 -f "$work/archive"
sql 'DROP TABLE day1'
[ "$(sql "SELECT count(*)=1 AND bool_and(tableoid='day2'::regclass AND watts=0) FROM readings")" = t ]
if sql "INSERT INTO readings VALUES ('2026-01-01 22:00',5,'expired','{}')" 2> "$work/error"; then exit 1; fi
grep -q 'no partition of relation' "$work/error"
check_hours '2/17,0/-,1/20,1/0'
pg_restore -e -d meters "$work/archive"
snapshot > "$work/after"
cmp "$work/before" "$work/after"
[ "$(sql "SELECT count(*),array_agg(watts ORDER BY observed) FILTER
    (WHERE to_tsvector('simple',note) @@ to_tsquery('simple','alert')
    AND meta @> '{\"site\":\"北\"}') FROM day1")" = '3|{10,7}' ]
echo 'Restored day1: UTF8 and JSONB preserved, alert hits={10,7}, expired writes rejected'
echo "Verified $1 series."
