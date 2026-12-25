#!/bin/sh
# Run through single.sh in a disposable cluster.
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) floor=5 policy=CASCADED ;;
    depot) floor=12 policy=LOCAL ;;
    *) exit 2 ;;
esac
expect() {
    actual=$(sql "$2")
    echo "$1 $actual"
    [ "$actual" = "$3" ] || {
        echo "Expected $3" >&2
        exit 1
    }
}
reject() {
    status=0
    psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$3" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -Eq "^ERROR:  ($2):" "$work/error"; then
        echo "Expected $2 for $1: $3" >&2
        cat "$work/error" >&2
        exit 1
    fi
    echo "$1 rejected $2"
}
expect release "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql "CREATE TABLE jobs(id integer PRIMARY KEY, ready boolean NOT NULL, units integer NOT NULL);
    INSERT INTO jobs VALUES (1,true,$floor),(2,true,$floor-1),(3,false,$floor+1)"
submit() {
    PGOPTIONS='-c lock_timeout=1s' psql -Xq -v ON_ERROR_STOP=1 -v setup="$1" -f /answer.sql
}
submit true
expect 'view policy' "SELECT table_name,is_updatable,check_option FROM information_schema.views
    WHERE table_schema='public' AND table_name IN ('pending','queue') ORDER BY table_name" "pending|YES|NONE
queue|YES|$policy"
expect 'columns' "SELECT relname,string_agg(attname||' '||atttypid::regtype,',' ORDER BY attnum)
    FROM pg_class JOIN pg_attribute ON attrelid=pg_class.oid
    WHERE relnamespace='public'::regnamespace AND relname IN ('pending','queue','board')
    AND attnum>0 AND NOT attisdropped GROUP BY relname ORDER BY relname" 'board|id integer,units integer
pending|id integer,ready boolean,units integer
queue|id integer,ready boolean,units integer'
expect 'visible IDs' "SELECT (SELECT array_agg(id ORDER BY id) FROM pending),
    (SELECT array_agg(id ORDER BY id) FROM queue)" '{1,2}|{1}'
expect 'stored report' "SELECT relkind,relispopulated FROM pg_class WHERE oid='board'::regclass" 'm|f'
reject 'unpopulated scan' 55000 'TABLE board'
reject 'first concurrent refresh' 0A000 'REFRESH MATERIALIZED VIEW CONCURRENTLY board'
sql 'REFRESH MATERIALIZED VIEW board'
report="SELECT id,units FROM board ORDER BY id"
expect 'first refresh' "$report" "1|$floor"

reject 'below minimum' 44000 "UPDATE queue SET units=$floor-1 WHERE id=1"
reject 'small insert' 44000 "INSERT INTO queue VALUES (4,true,$floor-1)"
if [ "$policy" = CASCADED ]; then
    reject 'leave pending' 44000 'UPDATE queue SET ready=false WHERE id=1'
else
    expect 'leave pending' "BEGIN; UPDATE queue SET ready=false WHERE id=1;
        SELECT ready,(SELECT count(*) FROM queue) FROM jobs WHERE id=1; ROLLBACK" 'f|0'
fi
sql "UPDATE queue SET units=units+2;
    INSERT INTO queue VALUES (4,true,$floor),(5,true,$floor+1);
    DELETE FROM queue WHERE id=5"
fresh="1|$((floor + 2))
4|$floor"
expect 'base rows' 'SELECT id,ready,units FROM jobs ORDER BY id' "1|t|$((floor + 2))
2|t|$((floor - 1))
3|f|$((floor + 1))
4|t|$floor"
expect 'live queue' 'SELECT id,units FROM queue ORDER BY id' "$fresh"
expect 'stale board' "$report" "1|$floor"

# Hold a reader's AccessShareLock and snapshot across both refresh attempts.
open_writer "BEGIN ISOLATION LEVEL REPEATABLE READ \; $report;"
reject 'ordinary refresh with reader' 55P03 "SET lock_timeout='250ms'; REFRESH MATERIALIZED VIEW board"
submit false
expect 'new reader' "$report" "$fresh"
finish_writer "$report; COMMIT;"
echo 'old reader before and after refresh'
cat "$work/writer.log"
[ "$(cat "$work/writer.log")" = "1|$floor
1|$floor" ] || exit 1

reject 'drop queue' 2BP01 'DROP VIEW queue RESTRICT'
expect 'cascade queue' "BEGIN; DROP VIEW queue CASCADE;
    SELECT to_regclass('queue') IS NULL,to_regclass('board') IS NULL,(SELECT count(*) FROM pending);
    ROLLBACK" 't|t|3'
expect 'cascade pending' "BEGIN; DROP VIEW pending CASCADE;
    SELECT to_regclass('pending') IS NULL,to_regclass('queue') IS NULL,to_regclass('board') IS NULL,
        (SELECT count(*) FROM jobs); ROLLBACK" 't|t|t|4'
expect 'restored board' "$report" "$fresh"
echo "Verified $release $site views."
