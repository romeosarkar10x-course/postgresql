#!/bin/sh
. /fieldwork/cluster.sh
sql "CREATE ROLE clerk LOGIN; CREATE SCHEMA counter AUTHORIZATION clerk;
ALTER ROLE clerk SET search_path=counter,pg_catalog; ALTER ROLE clerk SET statement_timeout='3s';"
export PGUSER=clerk
sql "CREATE TABLE tills(id int PRIMARY KEY, balance int NOT NULL CHECK(balance>=0));
CREATE TABLE audit(id int, old_amount int,new_amount int);
INSERT INTO tills VALUES(1,12),(2,8),(3,0);"
sql "$(cat /answer.sql)"
sql 'SELECT safe_fee(100),safe_fee(NULL);'
sql "DO \$\$ BEGIN
 IF safe_fee(NULL) IS NOT NULL OR safe_fee(101) IS DISTINCT FROM 6 OR safe_fee(0) IS DISTINCT FROM 0
 OR safe_fee(20) IS DISTINCT FROM 1 OR safe_fee(2147483647) IS DISTINCT FROM 107374183 THEN
 RAISE EXCEPTION 'Fee must round up five percent and preserve NULL'; END IF;
 IF NOT EXISTS(SELECT FROM pg_proc WHERE oid='safe_fee(integer)'::regprocedure AND prorettype='integer'::regtype AND provolatile='i')
 OR has_function_privilege('public','safe_fee(integer)','execute') THEN RAISE EXCEPTION 'Check return type, volatility and PUBLIC execution'; END IF;
 BEGIN CALL move_cash(1,2,99); RAISE EXCEPTION 'Overdraft accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN CALL move_cash(1,9,1); RAISE EXCEPTION 'Missing till accepted'; EXCEPTION WHEN no_data_found THEN NULL; END;
 END \$\$;"
sql "BEGIN; CALL move_cash(1,2,3); SELECT * FROM tills ORDER BY id; ROLLBACK;"
[ "$(sql 'SELECT array_agg(balance ORDER BY id) FROM tills')" = '{12,8,0}' ]
[ "$(sql 'SELECT count(*) FROM audit')" = 0 ]
sql "CALL move_cash(1,2,3); UPDATE tills SET balance=balance+1 WHERE id IN (2,3); UPDATE tills SET balance=balance"
[ "$(sql 'SELECT array_agg(balance ORDER BY id) FROM tills')" = '{9,12,1}' ]
[ "$(sql 'SELECT array_agg((id,old_amount,new_amount)::text ORDER BY id,old_amount) FROM audit')" = '{"(1,12,9)","(2,8,11)","(2,11,12)","(3,0,1)"}' ] || {
    echo 'Record each changed row exactly once.'
    exit 1
}
echo 'Fee, transfer, exception, rollback and audit checks passed.'
