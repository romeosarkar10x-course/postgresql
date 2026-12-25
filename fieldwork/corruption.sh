#!/bin/sh
. /fieldwork/cluster.sh
rows=${DRILL_ROWS:-6}
case "$rows" in
    0* | *[!0-9]*) exit 2 ;;
esac
[ "$rows" -ge 5 ] && [ "$rows" -le 10000 ] || exit 2
cd "$work"
mkdir archive
cat >> "$cluster/postgresql.conf" << CONFIG
archive_mode = on
archive_command = 'test -f "$work/archive/%f" || cp "%p" "$work/archive/%f"'
CONFIG
pg_ctl -D "$cluster" -l "$work/log" -w restart > /dev/null
sql "CREATE TABLE receipts(id int PRIMARY KEY, coins int NOT NULL CHECK(coins>=0));
INSERT INTO receipts SELECT i,i*10 FROM generate_series(1,$rows) i"
pg_basebackup -D base -X stream --checkpoint=fast
pg_verifybackup base

# Simulate an unreadable file on a spare copy. Require a specific verification failure.
cp -R base unreadable
chmod 000 unreadable/global/pg_control
if pg_verifybackup unreadable > verify.log 2>&1; then
    echo 'Unreadable backup passed verification' >&2
    exit 1
fi
grep 'global/pg_control.*Permission denied' verify.log

seal_segment() {
    segment=$(sql 'SELECT pg_walfile_name(pg_current_wal_insert_lsn())')
    sql 'SELECT pg_switch_wal()'
    await_sql "SELECT pg_stat_file('pg_wal/archive_status/$segment.done', true) IS DISTINCT FROM NULL"
}
sql "SELECT pg_create_restore_point('opening')"
seal_segment
sql "UPDATE receipts SET coins=coins+7 WHERE id=$rows"
seal_segment
gap=$segment

# In this fresh cluster the transaction ID fits in 32 bits.
verify_copy
bad=$(sql "BEGIN; SELECT pg_current_xact_id(); DELETE FROM receipts WHERE id IN (2,$rows);
UPDATE receipts SET coins=0 WHERE id=3; COMMIT")
echo "rows=$rows bad_xid=$bad missing_segment=$gap"
sql "UPDATE receipts SET coins=11 WHERE id=1;
INSERT INTO receipts VALUES(2,123),($rows+1,99);
SELECT * FROM receipts WHERE id IN (1,2,3,$rows,$rows+1) ORDER BY id"
seal_segment
mv "archive/$gap" held

# Require promotion before exporting anything from the recovery socket.
restore() {
    target=$1
    cp -R base "$target"
    cat >> "$target/postgresql.conf" << CONFIG
port = 5433
archive_mode = off
hot_standby = off
restore_command = 'cp "$work/archive/%f" "%p"'
recovery_target_action = 'promote'
$2
CONFIG
    touch "$target/recovery.signal"
    pg_ctl -D "$target" -l "$work/$target.log" -w start > /dev/null || return 1
    PGPORT=5433 await_sql "SELECT NOT pg_is_in_recovery()" 2> /dev/null
}
before_bad="recovery_target_xid = '$bad'
recovery_target_inclusive = false"
if restore blocked "$before_bad"; then
    echo 'Unexpectedly reached transaction across WAL gap' >&2
    exit 1
fi
grep "$gap.*No such file" blocked.log
grep 'recovery ended before configured recovery target was reached' blocked.log
restore early "recovery_target_name = 'opening'" || {
    cat early.log
    exit 1
}
[ "$(PGPORT=5433 sql "SELECT coins FROM receipts WHERE id=$rows")" = "$((rows * 10))" ]
grep 'recovery stopping at restore point' early.log
pg_ctl -D early -w stop > /dev/null
mv held "archive/$gap"
restore standby "$before_bad" || {
    cat standby.log
    exit 1
}
grep "recovery stopping before commit of transaction $bad" standby.log
PGPORT=5433 sql "COPY (SELECT * FROM receipts WHERE id IN (2,3,$rows) ORDER BY id) TO STDOUT" > recovered

# Validate both sides under a write lock. Only the missing and still-corrupt rows need repair.
psql -Xq -v ON_ERROR_STOP=1 << SQL
BEGIN;
LOCK TABLE receipts IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE prior (LIKE receipts INCLUDING ALL) ON COMMIT DROP;
\copy prior FROM 'recovered'
SELECT id, prior.coins AS recovered, receipts.coins AS live FROM prior LEFT JOIN receipts USING(id) ORDER BY id;
DO \$\$ BEGIN
 IF (SELECT array_agg((id,coins)::text ORDER BY id) FROM prior)
 IS DISTINCT FROM ARRAY['(2,20)','(3,30)','($rows,$((rows * 10 + 7)))']
 OR (SELECT coins FROM receipts WHERE id=2) IS DISTINCT FROM 123
 OR (SELECT coins FROM receipts WHERE id=3) IS DISTINCT FROM 0
 OR EXISTS(SELECT FROM receipts WHERE id=$rows) THEN
 RAISE EXCEPTION 'Unexpected recovered values or intervening writes';
 END IF;
END \$\$;
INSERT INTO receipts SELECT * FROM prior WHERE id=$rows RETURNING *;
UPDATE receipts r SET coins=p.coins FROM prior p WHERE r.id=p.id AND r.id=3 RETURNING r.*;
DO \$\$ BEGIN
 IF EXISTS (
   SELECT FROM receipts FULL JOIN (
     SELECT i AS id, CASE i WHEN 1 THEN 11 WHEN 2 THEN 123 WHEN $rows THEN i*10+7
       WHEN $rows+1 THEN 99 ELSE i*10 END AS expected FROM generate_series(1,$rows+1) i
   ) e USING(id) WHERE coins IS DISTINCT FROM expected
 ) THEN RAISE EXCEPTION 'Repair diverged from the expected ledger'; END IF;
END \$\$;
COMMIT;
SQL
echo "Verified all $((rows + 1)) receipts including later valid writes."
