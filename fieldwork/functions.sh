#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
sql "CREATE DATABASE labels TEMPLATE template0 ENCODING 'UTF8'"
export PGDATABASE=labels
export PGOPTIONS='-c statement_timeout=3s -c timezone=UTC -c datestyle=ISO,MDY'
expect() {
    actual=$(sql "$2")
    printf '%s %s\n' "$1" "$actual"
    [ "$actual" = "$3" ] || {
        printf 'Expected %s\n' "$3" >&2
        exit 1
    }
}
# JSON quotes distinguish empty text and the string "null" from SQL NULL.
probe() {
    expect "$1 $2" "SELECT pg_typeof(v), coalesce(to_json(v)::text, 'NULL') FROM (SELECT ($2) AS v) s" "$3|$4"
    case "$1" in
        null) has_null=yes ;;
        empty) has_empty=yes ;;
        boundary) has_boundary=yes ;;
        *) exit 1 ;;
    esac
}
reject() {
    status=0
    psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "SELECT ($1)" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -Eq "^ERROR:  $2:" "$work/error"; then
        echo "Expected $2 for $1" >&2
        cat "$work/error" >&2
        exit 1
    fi
    printf 'rejected %s %s\n' "$1" "$2"
    has_error=yes
}
expect release "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
for fixture in /fieldwork/functions/*.case; do
    has_null=no has_empty=no has_boundary=no has_error=no
    . "$fixture"
    [ "$has_null/$has_empty/$has_boundary/$has_error" = yes/yes/yes/yes ] || exit 1
    echo "Checked $(basename "$fixture" .case)"
done

case "$site" in
    harbour)
        rows="(1,'A-07',5,2),(2,'B-00',4,0),(3,'',9,3),(4,NULL,3,2)"
        report='1|07|2
2|00|NULL'
        ;;
    depot)
        rows="(1,'AB-09',3,1),(2,'C-90',-5,2),(3,'D-01x',2,1),(4,'E-03',0,4),
              (5,'e-09',1,2),(6,'F-12',3,NULL),(7,'G-00',NULL,0),(8,'H-2',3,1)"
        report='2|90|-2
4|03|0
6|12|NULL
7|00|NULL'
        ;;
esac
sql "CREATE TABLE batches(id integer PRIMARY KEY, label text, units integer, crates integer);
    INSERT INTO batches VALUES $rows"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
expect 'report kind' "SELECT relkind FROM pg_class WHERE oid='packing'::regclass" v
expect 'report columns' "SELECT string_agg(attname || ' ' || format_type(atttypid,atttypmod),',' ORDER BY attnum)
    FROM pg_attribute WHERE attrelid='packing'::regclass AND attnum>0 AND NOT attisdropped" 'id integer,code text,share integer'
report_sql="SELECT id, code, coalesce(share::text,'NULL') FROM packing ORDER BY id"
expect packing "$report_sql" "$report"
sql "UPDATE batches SET label=NULL;
    INSERT INTO batches VALUES (9,'Z-99',7,0),(10,'A-04',9,2),(11,'A-04',NULL,1)"
expect 'updated packing' "$report_sql" '9|99|NULL
10|04|4
11|04|NULL'
echo "Verified $release $site functions."
