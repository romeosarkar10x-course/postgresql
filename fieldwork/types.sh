#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
# The C locale can default to SQL_ASCII. Count UTF-8 characters in a dedicated database.
sql "CREATE DATABASE meter TEMPLATE template0 ENCODING 'UTF8'"
export PGDATABASE=meter
export PGOPTIONS='-c lc_monetary=C -c statement_timeout=3s'

expect() {
    actual=$(sql "$2")
    echo "$1 $actual"
    [ "$actual" = "$3" ] || {
        echo "Expected $3" >&2
        exit 1
    }
    succeeded=yes
}
reject() {
    status=0
    psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$3" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -Eq "^ERROR:  $2:" "$work/error"; then
        echo "Expected $2 for $1: $3" >&2
        cat "$work/error" >&2
        exit 1
    fi
    echo "$1 rejected $2"
    rejected=yes
}
expect release "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
for fixture in /fieldwork/types/*.case; do
    succeeded=no rejected=no
    . "$fixture"
    [ "$succeeded" = yes ] && [ "$rejected" = yes ] || exit 1
    echo "Checked $(basename "$fixture" .case)"
done

case "$site" in
    harbour)
        rows="(1,12.345,4),(2,-1.005,0),(3,7,'NaN'),(4,5,'Infinity'),(5,0,'-Infinity')"
        report='1|12.35|12.35
2|-1.01|-1.01'
        ;;
    depot)
        rows="(1,999.994,-2),(2,0.005,'NaN'),(3,0.005,0),(4,-2.675,1),(5,0,NULL),(6,3,'-Infinity'),(7,1,'Infinity')"
        report='1|999.99|999.99
3|0.01|0.01
4|-2.68|-2.68'
        ;;
esac
sql "CREATE TABLE readings(id integer PRIMARY KEY, amount numeric, reading double precision);
    INSERT INTO readings VALUES $rows"
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
expect 'report kind' "SELECT relkind FROM pg_class WHERE oid='settlement'::regclass" v
expect 'report types' "SELECT string_agg(format_type(atttypid,atttypmod),',' ORDER BY attnum)
    FROM pg_attribute WHERE attrelid='settlement'::regclass AND attnum>0 AND NOT attisdropped" 'integer,numeric(5,2),money'
expect settlement 'SELECT id, rounded, charge::numeric FROM settlement ORDER BY id' "$report"
sql "UPDATE readings SET reading='NaN';
    INSERT INTO readings VALUES (8,-0.005,0),(9,0.125,-5)"
expect 'updated settlement' 'SELECT id, rounded, charge::numeric FROM settlement ORDER BY id' '8|-0.01|-0.01
9|0.13|0.13'
echo "Verified $release $site types."
