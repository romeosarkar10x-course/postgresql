#!/bin/sh
. /fieldwork/cluster.sh
sql "CREATE TABLE labels(id int PRIMARY KEY,raw text,normalized text);
INSERT INTO labels VALUES(1,'TEA'),(2,'INK')"
open_writer "BEGIN; UPDATE labels SET raw='MILK',normalized='milk' WHERE id=1;"
sql "WITH batch AS (SELECT id FROM labels WHERE normalized IS NULL FOR UPDATE SKIP LOCKED)
UPDATE labels l SET normalized=lower(raw) FROM batch b WHERE b.id=l.id RETURNING l.id" > "$work/ids"
[ "$(cat "$work/ids")" = 2 ]
finish_writer 'COMMIT;'
sql "BEGIN; UPDATE labels SET normalized=upper(raw); TABLE labels; ROLLBACK; TABLE labels;"
[ "$(sql 'SELECT array_agg(normalized ORDER BY id) FROM labels')" = '{milk,ink}' ]
echo 'Backfill skipped the live writer. Rollback preserved both labels.'
