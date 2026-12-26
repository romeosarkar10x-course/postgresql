#!/bin/sh
lab_major=${1%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$1" ]
sql "CREATE ROLE clerk LOGIN; CREATE TABLE sales(id integer PRIMARY KEY);
INSERT INTO sales VALUES (42)"
reject() {
    state=$1
    shift
    if "$@" > "$work/err" 2>&1 || ! grep -E "$state" "$work/err" > /dev/null; then
        cat "$work/err" >&2
        echo "Expected $state from $*" >&2
        exit 1
    fi
}
deny() { reject 42501 env PGPASSWORD=Market-101 psql -Xq -U clerk -v VERBOSITY=verbose -c "$1"; }
fail() { reject "$1" psql -Xq -v VERBOSITY=verbose -c "$2"; }
check() {
    result=$(sql "$1")
    [ "$result" = t ] || {
        echo "Expected true, got '$result' from $1" >&2
        exit 1
    }
}
restart() {
    pg_ctl -D "$cluster" -m fast -l "$work/log" -w restart > /dev/null || {
        tail "$work/log"
        exit 1
    }
    verify_copy
}
# Withhold CREATE even for trusted extensions. Roll back probe dependencies before DROP RESTRICT.
extension() {
    echo "Trying $1"
    deny "CREATE EXTENSION \"$1\""
    sql "CREATE EXTENSION \"$1\""
    fail 42710 "CREATE EXTENSION \"$1\""
    if [ "$1" = tcn ]; then
        # Notifications are delivered at commit. Keep the listener on this connection.
        psql -XAt -v ON_ERROR_STOP=1 -c 'LISTEN tcn' -c "$2" -c 'SELECT 1' > "$work/messages" 2>&1
        grep -Fq "\"sales\",I,\"id\"='43'" "$work/messages"
        sql "DROP TRIGGER changed ON sales; DELETE FROM sales WHERE id=43"
    else
        check "BEGIN; $2; ROLLBACK"
    fi
    sql "DROP EXTENSION \"$1\" RESTRICT"
    check "SELECT NOT EXISTS (SELECT FROM pg_extension WHERE extname='$1')"
    if [ "$1" = pg_stat_statements ]; then
        # The preload still exists until the final restart.
        return
    fi
    echo "verified $1"
}
extension amcheck "SELECT bt_index_check('sales_pkey')::text = ''"
extension bloom "CREATE INDEX filter ON sales USING bloom(id); SELECT indisvalid FROM pg_index WHERE indexrelid='filter'::regclass"
extension btree_gin "CREATE INDEX inverted ON sales USING gin(id); SELECT indisvalid FROM pg_index WHERE indexrelid='inverted'::regclass"
extension btree_gist "CREATE INDEX ranges ON sales USING gist(id); SELECT indisvalid FROM pg_index WHERE indexrelid='ranges'::regclass"
extension citext "SELECT 'Sale'::citext = 'sale'"
extension cube "SELECT cube_distance('(0,0)', '(3,4)')=5"
extension dblink "SELECT id=42 FROM dblink('host=$work dbname=postgres','TABLE sales') AS s(id int)"
extension dict_int "SELECT ts_lexize('intdict','12345678')=ARRAY['123456']"
extension dict_xsyn "ALTER TEXT SEARCH DICTIONARY xsyn (RULES='xsyn_sample'); SELECT 'sn'=ANY(ts_lexize('xsyn','supernova'))"
sql "CREATE EXTENSION cube"
extension earthdistance "SELECT earth_distance(ll_to_earth(0,0), ll_to_earth(0,1)) BETWEEN 111000 AND 112000"
sql "DROP EXTENSION cube"
echo 42 > "$work/import"
extension file_fdw "CREATE SERVER localfile FOREIGN DATA WRAPPER file_fdw;
CREATE FOREIGN TABLE imported(id int) SERVER localfile OPTIONS(filename '$work/import'); SELECT id=42 FROM imported"
extension fuzzystrmatch "SELECT levenshtein('pear','pears')=1"
extension hstore "SELECT ('sku=>tea'::hstore -> 'sku')='tea'"
extension intagg "SELECT int_array_aggregate(id)=ARRAY[42] FROM sales"
extension intarray "SELECT sort(ARRAY[2,1])=ARRAY[1,2]"
extension isn "SELECT '9780306406157'::isbn13='0-306-40615-2'::isbn13"
extension lo "CREATE TABLE photos (pic lo); CREATE TRIGGER clean BEFORE DELETE ON photos FOR EACH ROW EXECUTE FUNCTION lo_manage(pic);
INSERT INTO photos VALUES(lo_create(123456)); DELETE FROM photos; SELECT NOT EXISTS(SELECT FROM pg_largeobject_metadata WHERE oid=123456)"
extension ltree "SELECT 'stall.tea'::ltree <@ 'stall'::ltree"
extension pageinspect "SELECT pagesize=8192 FROM page_header(get_raw_page('sales',0))"
extension pg_buffercache "SELECT count(*)>0 FROM pg_buffercache WHERE relfilenode=pg_relation_filenode('sales')"
extension pgcrypto "SELECT digest('tea','sha256')=digest('tea','sha256') AND digest('tea','sha256')<>digest('coffee','sha256')"
extension pg_freespacemap "SELECT avail>=0 FROM pg_freespace('sales') WHERE blkno=0"
extension pg_prewarm "SELECT pg_prewarm('sales')=1"
extension pgrowlocks "DO \$\$ BEGIN PERFORM * FROM sales FOR UPDATE; END \$\$; SELECT count(*)=1 FROM pgrowlocks('sales')"
extension pgstattuple "SELECT tuple_count=1 FROM pgstattuple('sales')"
extension pg_surgery "CREATE TABLE doomed AS TABLE sales; DO \$\$ BEGIN PERFORM heap_force_kill('doomed', ARRAY['(0,1)'::tid]); END \$\$; SELECT count(*)=0 FROM doomed"
extension pg_trgm "SELECT similarity('pear','pear')=1"
extension pg_visibility "SELECT count(*)=1 FROM pg_visibility_map('sales')"
start=$(sql 'SELECT pg_current_wal_insert_lsn()')
sql "UPDATE sales SET id=id"
extension pg_walinspect "SELECT count(*)>0 FROM pg_get_wal_records_info('$start',pg_current_wal_lsn()) WHERE resource_manager='Heap'"
extension postgres_fdw "CREATE SERVER loop FOREIGN DATA WRAPPER postgres_fdw OPTIONS(host '$work', dbname 'postgres');
CREATE USER MAPPING FOR CURRENT_USER SERVER loop; CREATE FOREIGN TABLE imported(id int) SERVER loop OPTIONS(table_name 'sales'); SELECT id=42 FROM imported"
extension seg "SELECT '1 .. 4'::seg @> '2'::seg"
extension refint "CREATE TABLE receipt(id int); CREATE TRIGGER fk AFTER INSERT ON receipt FOR EACH ROW EXECUTE FUNCTION check_primary_key('id','sales','id');
INSERT INTO receipt VALUES(42); SELECT id=42 FROM receipt"
extension autoinc "CREATE SEQUENCE ticket; CREATE TRIGGER issue BEFORE INSERT ON sales FOR EACH ROW EXECUTE FUNCTION autoinc('id','ticket');
INSERT INTO sales VALUES(NULL); SELECT min(id)=1 FROM sales"
extension insert_username "ALTER TABLE sales ADD clerk text; CREATE TRIGGER stamp BEFORE UPDATE ON sales FOR EACH ROW EXECUTE FUNCTION insert_username('clerk');
UPDATE sales SET id=id; SELECT clerk=current_user FROM sales"
extension moddatetime "ALTER TABLE sales ADD modified timestamp; CREATE TRIGGER stamp BEFORE UPDATE ON sales FOR EACH ROW EXECUTE FUNCTION moddatetime('modified');
UPDATE sales SET id=id; SELECT modified IS NOT NULL FROM sales"
extension sslinfo "SELECT NOT ssl_is_used()"
extension tablefunc "SELECT qty=42 FROM crosstab('SELECT 1,2,42') AS p(id int,qty int)"
extension tcn "CREATE TRIGGER changed AFTER INSERT ON sales FOR EACH ROW EXECUTE FUNCTION triggered_change_notification();
INSERT INTO sales VALUES(43)"
extension tsm_system_rows "SELECT count(*)=1 FROM sales TABLESAMPLE SYSTEM_ROWS(1)"
extension tsm_system_time "SELECT count(*)=1 FROM sales TABLESAMPLE SYSTEM_TIME(1000)"
extension unaccent "SELECT unaccent('café')='cafe'"
extension uuid-ossp "SELECT uuid_generate_v4() <> uuid_generate_v4()"
extension xml2 "SELECT xpath_string('<id>42</id>','/id')='42'"

# Session libraries disappear on disconnect.
deny "LOAD 'auto_explain'"
fail 42704 "SHOW auto_explain.log_min_duration"
sql "LOAD 'auto_explain'; SET auto_explain.log_min_duration=0; SELECT id AS plan_marker FROM sales" > /dev/null
grep -q 'Query Text: .*plan_marker' "$work/log"
check "SELECT current_setting('auto_explain.log_min_duration',true) IS NULL"
echo "verified auto_explain"
if [ "$lab_major" = 18 ]; then
    deny "LOAD 'pg_overexplain'"
    sql "LOAD 'pg_overexplain'; EXPLAIN (DEBUG) TABLE sales" > "$work/plan"
    grep -q 'Plan Node ID' "$work/plan"
    fail 42601 "EXPLAIN (DEBUG) TABLE sales"
    echo "verified pg_overexplain"
fi

# Load cluster hooks together and keep backups outside PGDATA.
for lib in auth_delay passwordcheck basebackup_to_shell sepgsql pg_stat_statements; do
    deny "ALTER SYSTEM SET shared_preload_libraries='$lib'"
done
deny "ALTER SYSTEM SET archive_library='basic_archive'"
fail 55000 "LOAD 'sepgsql'"
cp "$cluster/postgresql.conf" "$work/original"
sed -i '1i local all clerk scram-sha-256' "$cluster/pg_hba.conf"
mkdir "$work/archive" "$work/backup"
cat >> "$cluster/postgresql.conf" << CONF
shared_preload_libraries = 'auth_delay,passwordcheck,basebackup_to_shell,sepgsql,pg_stat_statements'
auth_delay.milliseconds = 400
basebackup_to_shell.command = 'cat > $work/backup/%f'
archive_mode = on
archive_library = 'basic_archive'
basic_archive.archive_directory = '$work/archive'
wal_level = logical
CONF
restart
check "SELECT current_setting('auth_delay.milliseconds')='400ms'"
before=$(date +%s%N)
reject 'password authentication failed' env PGPASSWORD=invalid psql -U clerk -c 'SELECT 1'
[ $(($(date +%s%N) - before)) -ge 380000000 ]
fail 22023 "ALTER ROLE clerk PASSWORD 'a'"
sql "ALTER ROLE clerk PASSWORD 'Market-101'"
# Expose only the read-only client context probe. Disabled SELinux returns NULL.
check "CREATE FUNCTION client_label() RETURNS text AS '\$libdir/sepgsql','sepgsql_getcon' LANGUAGE C;
SELECT client_label() IS NULL"
fail 22023 "SECURITY LABEL FOR sepgsql ON TABLE sales IS 'fixture'"
sql "DROP FUNCTION client_label()"
extension pg_stat_statements "SELECT count(*)>0 FROM pg_stat_statements WHERE query LIKE '%client_label%'"
reject 'detail|parameter' pg_basebackup -X none --target=shell:bad -c fast
pg_basebackup -X none --target=shell -c fast
[ -s "$work/backup/base.tar" ]
# Break the archive destination, observe refusal and restore it before the next retry.
mv "$work/archive" "$work/held"
sql "UPDATE sales SET id=id"
segment=$(sql 'SELECT pg_walfile_name(pg_switch_wal())')
await_sql "SELECT last_failed_wal='$segment' FROM pg_stat_archiver"
mv "$work/held" "$work/archive"
await_sql "SELECT EXISTS(SELECT FROM pg_ls_dir('$work/archive') AS f WHERE f='$segment')"
cmp "$work/archive/$segment" "$cluster/pg_wal/$segment"
deny "SELECT pg_create_logical_replication_slot('probe','test_decoding')"
sql "SELECT pg_create_logical_replication_slot('probe','test_decoding')" > /dev/null
sql "INSERT INTO sales VALUES (44)"
sql "CHECKPOINT"
check "SELECT bool_or(data LIKE '%sales: INSERT:%44%') FROM pg_logical_slot_get_changes('probe',NULL,NULL)"
if [ "$lab_major" = 18 ]; then
    extension pg_logicalinspect "SELECT count(*)>0 FROM pg_ls_logicalsnapdir() s, pg_get_logical_snapshot_meta(s.name) m WHERE m.version>0"
fi
sql "SELECT pg_drop_replication_slot('probe')" > /dev/null
fail 42704 "SELECT * FROM pg_logical_slot_get_changes('probe',NULL,NULL)"
echo "verified test_decoding"
cp "$work/original" "$cluster/postgresql.conf"
sed -i '1d' "$cluster/pg_hba.conf"
restart
check "SELECT current_setting('shared_preload_libraries')='' AND current_setting('archive_library')='' AND current_setting('archive_mode')='off'"
sql "ALTER ROLE clerk PASSWORD 'a'"
for lib in auth_delay passwordcheck basebackup_to_shell sepgsql basic_archive pg_stat_statements; do echo "verified $lib"; done

# Install private links to version-specific binaries and remove them after use.
mkdir "$work/tools"
sql "REVOKE CONNECT ON DATABASE postgres FROM PUBLIC; SELECT lo_create(654321)" > /dev/null
for tool in oid2name vacuumlo; do
    path=$work/tools/$tool
    ln -s "$(pg_config --bindir)/$tool" "$path"
    "$path" --version | grep -F "$1"
    if [ "$tool" = oid2name ]; then
        reject "permission denied for database" "$path" -U clerk -d postgres
        reject "does not exist" "$path" -d absent_fixture
        "$path" -d postgres -f "$(sql "SELECT pg_relation_filenode('sales')")" | grep -w sales
    else
        reject "permission denied for database" "$path" -U clerk postgres
        reject "does not exist" "$path" absent_fixture
        "$path" -n postgres
        check "SELECT EXISTS(SELECT FROM pg_largeobject_metadata WHERE oid=654321)"
        "$path" postgres
        check "SELECT NOT EXISTS(SELECT FROM pg_largeobject_metadata WHERE oid=654321)"
    fi
    rm "$path"
    [ ! -e "$path" ]
    echo "verified $tool"
done
echo "Verified $1 bundled."
