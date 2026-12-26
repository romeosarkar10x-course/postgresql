#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
sql "CREATE DATABASE labels TEMPLATE template0 ENCODING 'UTF8'"
export PGDATABASE=labels PGOPTIONS='-c statement_timeout=3s'
expect() {
    actual=$(sql "$2")
    printf '%s %s\n' "$1" "$actual"
    [ "$actual" = "$3" ] || {
        printf 'Expected %s\n' "$3" >&2
        exit 1
    }
}
reject() {
    status=0
    psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$2" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -Eq "^ERROR:  $3:" "$work/error"; then
        echo "Expected $3 for $1" >&2
        cat "$work/error" >&2
        exit 1
    fi
    echo "rejected $1 $3"
}
expect release "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql "CREATE COLLATION byte_order (provider=libc, locale='C');
     CREATE COLLATION directory (provider=icu, locale='de-u-ks-level2', deterministic=false)"
for fixture in /fieldwork/locale/*.case; do
    . "$fixture"
    echo "Checked $(basename "$fixture" .case)"
done

case "$site" in
    harbour)
        rows="(1,'Öl'),(2,'Zug'),(3,'öl'),(4,NULL)"
        report='{1,3}'
        ;;
    depot)
        rows="(1,'É'),(2,'e'),(3,NULL),(4,'E'),(5,U&'e\0301'),(6,NULL),(7,'é'),(8,''),(9,'z')"
        report='{1,5,7}
{2,4}'
        ;;
esac
sql "CREATE TABLE incoming(id integer PRIMARY KEY, label text COLLATE byte_order);
     INSERT INTO incoming VALUES $rows"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
expect 'report kind' "SELECT relkind FROM pg_class WHERE oid='collisions'::regclass" v
expect 'report columns' "SELECT string_agg(attname || ' ' || format_type(atttypid,atttypmod),',' ORDER BY attnum)
    FROM pg_attribute WHERE attrelid='collisions'::regclass AND attnum>0 AND NOT attisdropped" 'ids integer[]'
report_sql='SELECT ids FROM collisions ORDER BY ids'
expect collisions "$report_sql" "$report"
sql "UPDATE incoming SET label=NULL;
     INSERT INTO incoming VALUES (10,''),(11,'A'),(12,''),(13,'a'),(14,'A'),(15,'á')"
expect 'updated collisions' "$report_sql" '{10,12}
{11,13,14}'
echo "Verified $release $site locale."
