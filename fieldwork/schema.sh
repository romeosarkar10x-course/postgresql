#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
export PGOPTIONS='-c statement_timeout=3s'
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
        cat "$work/error" >&2
        exit 1
    fi
    echo "rejected $1 $3"
}
expect release "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql "CREATE ROLE curator LOGIN;
     CREATE ROLE clerk LOGIN;
     CREATE SCHEMA manifest AUTHORIZATION curator;
     SET ROLE curator;
     CREATE TABLE manifest.dock(id integer PRIMARY KEY, label varchar(12) NOT NULL UNIQUE);
     CREATE TABLE manifest.load(id integer PRIMARY KEY, old text, dock_id integer NOT NULL REFERENCES manifest.dock,
                                units numeric(6,2) DEFAULT 1.25 CHECK (units > 0));
     ALTER TABLE manifest.load DROP COLUMN old;
     GRANT USAGE ON SCHEMA manifest TO clerk;
     GRANT SELECT(id) ON manifest.load TO clerk;
     INSERT INTO manifest.dock VALUES (1,'A');
     INSERT INTO manifest.load(id,dock_id) VALUES (2,1)"
columns='dock.id:1,dock.label:2,load.id:1,load.dock_id:3,load.units:4'
if [ "$site" = depot ]; then
    sql "SET ROLE curator;
         ALTER TABLE manifest.load ADD COLUMN \"Bin code\" varchar(7) DEFAULT 'B' NOT NULL;
         ALTER TABLE manifest.load ADD CONSTRAINT bin_key UNIQUE (dock_id,\"Bin code\")"
    columns="$columns,load.Bin code:5"
fi
# Compare logical positions, ignoring holes left by dropped attributes and physical OIDs.
signature() {
    sql "SET search_path=pg_catalog;
         SELECT c.relname, 'column', row_number() OVER (PARTITION BY c.oid ORDER BY a.attnum),
                a.attname, format_type(a.atttypid,a.atttypmod), a.attnotnull, pg_get_expr(d.adbin,d.adrelid)
         FROM pg_class c JOIN pg_attribute a ON a.attrelid=c.oid
         LEFT JOIN pg_attrdef d ON (d.adrelid,d.adnum)=(c.oid,a.attnum)
         WHERE c.relnamespace='$1'::regnamespace AND c.relkind='r' AND a.attnum>0 AND NOT a.attisdropped
         UNION ALL
         SELECT c.relname, 'constraint', 0, k.conname, k.contype::text, k.convalidated,
                replace(pg_get_constraintdef(k.oid),'REFERENCES $1.', 'REFERENCES local.')
         FROM pg_class c JOIN pg_constraint k ON k.conrelid=c.oid
         WHERE c.relnamespace='$1'::regnamespace AND k.contype IN ('p','u','c','f')
         ORDER BY 1,2,3,4"
}
source=$(signature manifest)
printf 'source\n%s\n' "$source"
for role in curator clerk; do
    sql "CREATE SCHEMA rebuilt AUTHORIZATION $role"
    export PGUSER=$role
    tables=dock,load
    visible=$columns
    keys='CHECK,FOREIGN KEY,PRIMARY KEY,PRIMARY KEY,UNIQUE'
    if [ "$site" = depot ]; then keys="$keys,UNIQUE"; fi
    if [ "$role" = clerk ]; then
        tables=load
        visible=load.id:1
        keys=none
        expect readable 'SELECT id FROM manifest.load' 2
        reject hidden 'SELECT units FROM manifest.load' 42501
    fi
    expect "$role tables" "SELECT string_agg(table_name,',' ORDER BY table_name)
        FROM information_schema.tables WHERE table_schema='manifest'" "$tables"
    expect "$role columns" "SELECT string_agg(table_name||'.'||column_name||':'||ordinal_position,',' ORDER BY table_name,ordinal_position)
        FROM information_schema.columns WHERE table_schema='manifest'" "$visible"
    expect "$role keys" "SELECT coalesce(string_agg(constraint_type,',' ORDER BY constraint_type),'none')
        FROM information_schema.table_constraints WHERE table_schema='manifest'
        AND (constraint_type <> 'CHECK' OR constraint_name='load_units_check')" "$keys"
    expect "$role catalog" "SELECT string_agg(c.relname||'.'||a.attname||':'||a.attnum,',' ORDER BY c.relname,a.attnum)
        FROM pg_class c JOIN pg_attribute a ON a.attrelid=c.oid
        WHERE c.relnamespace='manifest'::regnamespace AND c.relkind='r' AND a.attnum>0 AND NOT a.attisdropped" "$columns"
    psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
    expect "$role report kind" "SELECT relkind FROM pg_class WHERE oid='rebuilt.visible'::regclass" v
    expect "$role visible copy" "SELECT string_agg(table_name||'.'||column_name||':'||ordinal_position,',' ORDER BY table_name,ordinal_position)
        FROM rebuilt.visible" "$visible"
    export PGUSER=postgres
    if [ "$role" = clerk ]; then
        sql 'GRANT SELECT(units) ON manifest.load TO clerk'
        PGUSER=clerk expect 'expanded report' "SELECT string_agg(column_name,',' ORDER BY ordinal_position)
            FROM rebuilt.visible" 'id,units'
    fi
    copy=$(signature rebuilt)
    [ "$copy" = "$source" ] || {
        printf 'Schema mismatch\n%s\n' "$copy" >&2
        exit 1
    }
    expect "$role empty" 'SELECT (SELECT count(*) FROM rebuilt.dock),count(*) FROM rebuilt.load' '0|0'
    expect "$role default" "INSERT INTO rebuilt.dock VALUES (9,'Z');
        INSERT INTO rebuilt.load(id,dock_id) VALUES (4,9) RETURNING units" 1.25
    reject foreign-key "INSERT INTO rebuilt.load(id,dock_id) VALUES (5,1)" 23503
    reject check "INSERT INTO rebuilt.load VALUES (6,9,0)" 23514
    reject unique "INSERT INTO rebuilt.dock VALUES (10,'Z')" 23505
    echo "Verified $role reconstruction."
    sql 'DROP SCHEMA rebuilt CASCADE' 2> /dev/null
done
echo "Verified $release $site schema."
