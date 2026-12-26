#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) base=10 a=3 b=8 c=2 final=5 ;;
    depot) base=40 a=11 b=31 c=29 final=0 ;;
    *) exit 2 ;;
esac
check() {
    observed=$(sql "$2")
    echo "$1 $observed"
    [ "$observed" = "$3" ] || {
        echo "Expected $1 $3" >&2
        exit 1
    }
}
error() {
    observed=$(printf '%s;\n%s\n' "$2" '\echo :SQLSTATE' | psql -XAtq)
    echo "$1 $observed"
    [ "$observed" = "$3" ] || exit 1
}
state() {
    check "$1" "SELECT string_agg(id||'='||units,',' ORDER BY id) FROM desk.stock;
        SELECT coalesce(string_agg(receipts::text,',' ORDER BY seq),'-') FROM desk.receipts" "1=$2,2=90
$3"
}
check version "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql "CREATE ROLE processor;
     CREATE ROLE clerk;
     CREATE ROLE bystander;
     CREATE SCHEMA desk AUTHORIZATION processor;
     GRANT USAGE ON SCHEMA desk TO clerk,bystander;
     SET ROLE processor;
     CREATE TABLE desk.stock(id int PRIMARY KEY,units int NOT NULL CONSTRAINT enough CHECK(units>=0));
     INSERT INTO desk.stock VALUES(1,$base),(2,90);
     CREATE TABLE desk.receipts(seq int PRIMARY KEY,affected bigint,state text,reason text);
     CREATE TABLE desk.requests(seq int PRIMARY KEY,batch text,qty int);
     INSERT INTO desk.requests VALUES(4,'skip',1),(2,'run',$b),(1,'run',$a),(3,'run',$c);
     CREATE TABLE desk.\"Dock \"\"B\" (LIKE desk.requests INCLUDING ALL);
     INSERT INTO desk.\"Dock \"\"B\" SELECT seq, CASE WHEN batch='run' THEN 'O''Brien' ELSE batch END,qty FROM desk.requests;"
psql -Xq -v ON_ERROR_STOP=1 -c 'SET ROLE processor' -f /answer.sql
state "$release $site opening" "$base" -
check grants "SELECT count(*) FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(proacl,acldefault('f',proowner))) a
    WHERE pronamespace='desk'::regnamespace AND a.grantee<>proowner
    AND NOT (p.oid='desk.balance(int)'::regprocedure AND a.grantee='clerk'::regrole AND NOT a.is_grantable)" 0
check owner "SELECT proowner::regrole,prosecdef,provolatile,lanname,
    'search_path=pg_catalog, desk, pg_temp'=ANY(proconfig)
    FROM pg_proc JOIN pg_language ON prolang=pg_language.oid
    WHERE pg_proc.oid='desk.balance(int)'::regprocedure" 'processor|t|s|sql|t'
check access "SELECT has_schema_privilege('clerk','desk','CREATE'),
    has_function_privilege('clerk','desk.balance(int)','EXECUTE'),
    has_function_privilege('clerk','desk.settle(text,text,boolean)','EXECUTE'),
    has_function_privilege('clerk','desk.pairs(int)','EXECUTE'),
    (SELECT prosecdef FROM pg_proc WHERE oid='desk.settle(text,text,boolean)'::regprocedure)" 'f|t|f|f|f'
error outsider 'SET ROLE bystander; SELECT desk.balance(1)' 42501
error read 'SET ROLE clerk; SELECT * FROM desk.stock' 42501
error write 'SET ROLE clerk; UPDATE desk.stock SET units=1' 42501
check shadow "SET ROLE clerk; CREATE TEMP TABLE stock(id int,units int);
    INSERT INTO stock VALUES(1,999); SELECT desk.balance(1),desk.balance(2),desk.balance(99) IS NULL" "$base|90|t"
check snapshots "BEGIN;
    CREATE FUNCTION latest(int) RETURNS int LANGUAGE sql VOLATILE AS 'SELECT units FROM desk.stock WHERE id=\$1';
    UPDATE desk.stock SET units=units+1 WHERE id=1 RETURNING desk.balance(id),latest(id);
    SELECT desk.balance(1),latest(1); ROLLBACK" "$base|$((base + 1))
$((base + 1))|$((base + 1))"
check pairs "SELECT provolatile,proparallel,desk.pairs(0),desk.pairs(7),desk.pairs(8)
    FROM pg_proc WHERE oid='desk.pairs(int)'::regprocedure" 'i|s|0|3|4'
sql 'CREATE TABLE loads WITH (parallel_workers=2) AS SELECT generate_series(1,20000) AS qty; ANALYZE loads'
plan() {
    query="SET max_parallel_workers_per_gather=2; SET min_parallel_table_scan_size=0;
        SET parallel_setup_cost=0; SET parallel_tuple_cost=0;"
    count='SELECT count(*) FROM loads WHERE desk.pairs(qty)>=5000'
    result=$(sql "$query EXPLAIN (COSTS OFF) $count")
    echo "$1 $result"
    echo "$result" | grep -Fq 'pairs(qty)'
    if [ "$1" = safe ]; then
        echo "$result" | grep -Fq Gather
        echo "$result" | grep -Fq 'Parallel Seq Scan'
    else
        if echo "$result" | grep -Eq 'Gather|Parallel'; then exit 1; fi
    fi
    check "$1 count" "$query $count" 10001
}
plan safe
sql 'ALTER FUNCTION desk.pairs(int) PARALLEL UNSAFE'
plan unsafe
sql 'ALTER FUNCTION desk.pairs(int) PARALLEL SAFE'
sql 'CREATE TABLE checkpoints(n int);
     CREATE FUNCTION forbidden() RETURNS void LANGUAGE plpgsql AS $$ BEGIN INSERT INTO checkpoints VALUES(0); COMMIT; END $$'
error function 'SELECT forbidden()' 2D000
sql 'DO $$ BEGIN INSERT INTO checkpoints VALUES(1); COMMIT; INSERT INTO checkpoints VALUES(2); ROLLBACK; END $$'
check block 'TABLE checkpoints' 1
call="SET ROLE processor; CALL desk.settle('requests','run',false)"
error wrapped "BEGIN; $call" 2D000
state wrapped "$base" -
psql -Xq -v ON_ERROR_STOP=1 -c 'SET ROLE processor' -c "CALL desk.settle('requests','absent',false)"
state empty "$base" -
sql "ALTER TABLE desk.stock ADD CONSTRAINT audit_hold CHECK(units<>$((base - a)))"
error unrelated "$call" 23514
state unrelated "$base" -
sql "ALTER TABLE desk.stock DROP CONSTRAINT audit_hold"
error interrupted "SET ROLE processor; CALL desk.settle('Dock \"B','O''Brien',true)" P0001
state durable "$final" '(1,1,,),(2,0,23514,enough),(3,1,,)'
check lookup 'SET ROLE clerk; SELECT desk.balance(1)' "$final"
sql "TRUNCATE desk.receipts; UPDATE desk.stock SET units=$base WHERE id=1;
     UPDATE desk.requests SET qty=1 WHERE batch='run'"
psql -Xq -v ON_ERROR_STOP=1 -c 'SET ROLE processor' -c "CALL desk.settle('requests','run',false)"
state normal "$((base - 3))" '(1,1,,),(2,1,,),(3,1,,)'
sql 'TRUNCATE desk.receipts; DELETE FROM desk.stock WHERE id=1'
psql -Xq -v ON_ERROR_STOP=1 -c 'SET ROLE processor' -c "CALL desk.settle('requests','run',false)"
check missing "SELECT string_agg(receipts::text,',' ORDER BY seq) FROM desk.receipts" '(1,0,,),(2,0,,),(3,0,,)'
check untouched 'TABLE desk.stock' '2|90'
echo "Verified $release $site routines."
