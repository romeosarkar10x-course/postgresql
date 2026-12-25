#!/bin/sh
# Run through single.sh in a disposable cluster.
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) id=11 retained=11 source=boats ;;
    depot) id=42 retained=empty source=trains ;;
    *) exit 2 ;;
esac
check() {
    printf '%s %s\n' "$1" "$2"
    [ "$2" = "$3" ] || {
        echo "Expected $3" >&2
        exit 1
    }
}
expect() {
    actual=$(sql "$2")
    check "$1" "$actual" "$3"
}
expect release "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql 'CREATE DATABASE dispatch'
PGDATABASE=dispatch sql "CREATE TABLE boats(id integer); INSERT INTO boats VALUES (11);
    CREATE TABLE trains(id integer); INSERT INTO trains VALUES (42)"
sql "CREATE EXTENSION postgres_fdw;
    CREATE SERVER upstream FOREIGN DATA WRAPPER postgres_fdw OPTIONS (host '$work', dbname 'dispatch');
    CREATE USER MAPPING FOR CURRENT_USER SERVER upstream"

# Each -c commits separately. Start a second psql while the owner still holds scratch.
cat > "$work/observer.sql" << 'SQL'
SELECT 'observer',to_regclass('scratch') IS NULL,
    (SELECT count(*) FROM pg_class WHERE relname='scratch' AND relpersistence='t'),
    (SELECT id FROM receipts),(SELECT id FROM cache);
SQL
sessions=$(psql -XAtq -v ON_ERROR_STOP=1 -c '\o /dev/null' -f /answer.sql -c '\o' \
    -c "INSERT INTO receipts VALUES ($id); INSERT INTO cache VALUES ($id); INSERT INTO scratch VALUES ($id);
        SELECT 'before commit',id FROM scratch" \
    -c "SELECT 'owner',relkind,relpersistence,coalesce((SELECT coalesce(id::text,'null') FROM scratch),'empty')
        FROM pg_class WHERE oid='scratch'::regclass AND relnatts=1 AND EXISTS (SELECT FROM pg_attribute
            WHERE attrelid=oid AND attnum=1 AND attname='id' AND atttypid='integer'::regtype)" \
    -c "\\! psql -XAtq -v ON_ERROR_STOP=1 -f $work/observer.sql")
check sessions "$sessions" "before commit|$id
owner|r|t|$retained
observer|t|1|$id|$id"
await_sql "SELECT NOT EXISTS (SELECT FROM pg_class WHERE relname='scratch')"
expect 'after disconnect' "SELECT count(*) FROM pg_class WHERE relname='scratch'" 0
expect 'public relations' "SELECT relname,relkind,relpersistence,relispartition,attname,atttypid::regtype
    FROM pg_class JOIN pg_attribute ON attrelid=pg_class.oid
    WHERE relnamespace='public'::regnamespace AND attnum>0 AND NOT attisdropped
    AND relname IN ('receipts','cache','notes','returns','routes','local_route','manifest')
    ORDER BY relname,attnum" 'cache|r|u|f|id|integer
local_route|r|p|t|id|integer
manifest|f|p|f|id|integer
notes|r|p|f|id|integer
receipts|r|p|f|id|integer
returns|r|p|f|id|integer
routes|p|p|f|id|integer'
expect 'parent links' "SELECT inhrelid::regclass,inhparent::regclass FROM pg_inherits
    WHERE inhrelid IN ('returns'::regclass,'local_route'::regclass) ORDER BY inhrelid::regclass::text" 'local_route|routes
returns|notes'
sql "INSERT INTO notes VALUES ($id); INSERT INTO returns VALUES ($((id + 1)));
    INSERT INTO routes VALUES ($id)"
expect 'inherited scan' 'SELECT tableoid::regclass,id FROM notes ORDER BY id' "notes|$id
returns|$((id + 1))"
expect 'ONLY notes' 'SELECT id FROM ONLY notes' "$id"
expect 'routed scan' 'SELECT tableoid::regclass,id FROM routes' "local_route|$id"
expect 'ONLY routes' 'SELECT count(*) FROM ONLY routes' 0
expect 'foreign read' 'SELECT id FROM manifest' "$id"
PGDATABASE=dispatch sql "UPDATE $source SET id=id+2"
expect 'source changed' 'SELECT id FROM manifest' "$((id + 2))"
sql "INSERT INTO manifest VALUES ($((id + 3)))"
remote=$(PGDATABASE=dispatch sql "SELECT id FROM $source ORDER BY id")
check 'foreign write' "$remote" "$((id + 2))
$((id + 3))"

for mode in fast immediate; do
    verify_copy
    pg_ctl -D "$cluster" -m "$mode" -w stop > /dev/null
    pg_ctl -D "$cluster" -l "$work/log" -w start > /dev/null
    verify_copy
    cached=$id
    if [ "$mode" = immediate ]; then cached=empty; fi
    expect "$mode restart" "SELECT (SELECT id FROM receipts),coalesce((SELECT id::text FROM cache),'empty'),
        (SELECT array_agg(id ORDER BY id) FROM notes),(SELECT id FROM routes),
        (SELECT array_agg(id ORDER BY id) FROM manifest)" "$id|$cached|{$id,$((id + 1))}|$id|{$((id + 2)),$((id + 3))}"
done
echo "Verified $release $site table kinds."
