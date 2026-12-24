#!/bin/sh
. /fieldwork/cluster.sh
sql "CREATE TABLE receipts(id int PRIMARY KEY, coins int NOT NULL CHECK(coins>=0));
INSERT INTO receipts VALUES(1,40),(2,70),(3,10)"
pg_dump -Fc -f "$work/close.dump"
pg_restore -l "$work/close.dump" | grep 'TABLE DATA'
# An accidental committed delete is followed by two valid changes.
sql "DELETE FROM receipts WHERE id=2; UPDATE receipts SET coins=45 WHERE id=1;
INSERT INTO receipts VALUES(4,15); TABLE receipts"
createdb inspection
pg_restore --exit-on-error --single-transaction -d inspection "$work/close.dump"
[ "$(PGDATABASE=inspection sql 'SELECT count(*),sum(coins) FROM receipts')" = '3|120' ]
PGDATABASE=inspection sql 'COPY (SELECT * FROM receipts WHERE id=2) TO STDOUT' > "$work/missing"
for pass in 1 2; do
    psql -Xq -v ON_ERROR_STOP=1 << SQL
BEGIN;
CREATE TEMP TABLE recovered (LIKE receipts INCLUDING ALL) ON COMMIT DROP;
\copy recovered FROM '$work/missing'
INSERT INTO receipts SELECT * FROM recovered ON CONFLICT (id) DO NOTHING RETURNING *;
DO \$\$ BEGIN
 IF (SELECT array_agg((id,coins)::text ORDER BY id) FROM receipts)
 IS DISTINCT FROM ARRAY['(1,45)','(2,70)','(3,10)','(4,15)'] THEN
 RAISE EXCEPTION 'Reconciliation failed. Roll back the repair.';
 END IF;
END \$\$;
COMMIT;
SQL
done
sql 'SELECT * FROM receipts ORDER BY id'
echo 'Restored one receipt, retained newer changes and verified safe replay.'
