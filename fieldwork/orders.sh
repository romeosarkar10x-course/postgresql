#!/bin/sh
# Run through single.sh in a disposable cluster.
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) sku=tea qty=3 day=2026-02-01 counts="4|3|3|3" ;;
    depot) sku=lime qty=7 day=2028-02-29 counts="3|3|3|4" ;;
    *) exit 2 ;;
esac
expect() {
    actual=$(sql "$2")
    echo "$1 $actual"
    [ "$actual" = "$3" ] || {
        echo "Expected $3" >&2
        exit 1
    }
}
reject() {
    status=0
    psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$3" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -Eq "^ERROR:  ($2):" "$work/error"; then
        echo "Expected $2 for $1: $3" >&2
        cat "$work/error" >&2
        exit 1
    fi
    echo "$1 rejected $2"
}
expect release "SELECT split_part(current_setting('server_version'),' ',1)" "$release"
sql 'CREATE EXTENSION btree_gist'
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
expect 'public columns' "SELECT relname,relkind,string_agg(attname || ' ' || format_type(atttypid,atttypmod),', ' ORDER BY attname)
    FROM pg_class JOIN pg_attribute ON attrelid=pg_class.oid
    WHERE relnamespace='public'::regnamespace AND attnum>0 AND NOT attisdropped
      AND relname IN ('orders','lines','refunds','prices','line_values','order_totals')
    GROUP BY relname,relkind ORDER BY relname" 'line_values|v|gross_cents bigint, line_no integer, order_id bigint
lines|r|gross_cents bigint, line_no integer, order_id bigint, qty integer, sku text, unit_cents integer
order_totals|v|order_id bigint, total_cents numeric
orders|r|order_id bigint, receipt text
prices|r|during daterange, sku text, unit_cents integer
refunds|r|amount_cents integer, event_no integer, line_no integer, order_id bigint'
expect 'identity and generation' "SELECT attidentity FROM pg_attribute
    WHERE attrelid='orders'::regclass AND attname='order_id'
    UNION ALL SELECT attgenerated FROM pg_attribute WHERE attrelid='lines'::regclass AND attname='gross_cents'" 'a
s'
expect 'primary keys' "SELECT conrelid::regclass, string_agg(attname,',' ORDER BY attname)
    FROM pg_constraint c CROSS JOIN LATERAL unnest(conkey) k(num)
    JOIN pg_attribute ON attrelid=c.conrelid AND attnum=k.num
    WHERE contype='p' AND conrelid IN ('orders'::regclass,'lines'::regclass,'refunds'::regclass)
    GROUP BY conrelid ORDER BY conrelid::regclass::text" 'lines|line_no,order_id
orders|order_id
refunds|event_no,order_id'
expect 'empty tables' 'SELECT (SELECT count(*) FROM orders)+(SELECT count(*) FROM lines)
    +(SELECT count(*) FROM refunds)+(SELECT count(*) FROM prices)' 0
a=$(sql "INSERT INTO orders(receipt) VALUES ('A') RETURNING order_id")
b=$(sql "INSERT INTO orders(receipt) VALUES ('B') RETURNING order_id")
reject 'manual identity' 428C9 "INSERT INTO orders(order_id,receipt) VALUES (99,'C')"
reject 'duplicate receipt' 23505 "INSERT INTO orders(receipt) VALUES ('A')"
sql 'INSERT INTO orders(receipt) VALUES (NULL)'
if [ "$site" = depot ]; then
    reject 'second anonymous order' 23505 'INSERT INTO orders(receipt) VALUES (NULL)'
else
    sql 'INSERT INTO orders(receipt) VALUES (NULL)'
fi
price='INSERT INTO prices(sku,during,unit_cents) VALUES'
first="daterange(NULL,date '$day')"
second="daterange(date '$day',NULL)"
sql "$price ('$sku',$first,80),('$sku',$second,110),('mint',$second,90)"
reject overlap 23P01 "$price ('$sku',daterange(date '$day'-1,date '$day'+1),1)"
reject 'empty range' 23514 "$price ('$sku','empty',1)"
reject 'missing period' 23502 "$price ('$sku',NULL,1)"
reject 'missing product' 23502 "$price (NULL,$second,1)"
reject 'missing price' 23502 "$price ('ice',$second,NULL)"
reject 'negative price' 23514 "$price ('ice',$second,-1)"
if [ "$site" = depot ]; then
    sql "$price ('ice',$second,0)"
else
    reject 'zero price' 23514 "$price ('ice',$second,0)"
fi
line='INSERT INTO lines(order_id,line_no,sku,qty,unit_cents) VALUES'
refund='INSERT INTO refunds(order_id,event_no,line_no,amount_cents) VALUES'
sql "BEGIN;
    $refund ($a,1,1,10),($a,2,1,5),($b,1,1,1);
    $line ($a,1,'$sku',$qty,75),($a,2,'$sku',1,5),($b,1,'mint',1,9);
    COMMIT"
reject 'duplicate line' 23505 "$line ($a,1,'mint',1,1)"
reject 'unknown order' 23503 "$line ($a+1000,1,'mint',1,1)"
reject 'order deletion' '23503|23001' "DELETE FROM orders WHERE order_id=$a"
reject 'line deletion' '23503|23001' "DELETE FROM lines WHERE order_id=$a AND line_no=1"
reject 'missing SKU' 23502 "$line ($a,3,NULL,1,1)"
reject 'missing quantity' 23502 "$line ($a,3,'mint',NULL,1)"
reject 'missing charge' 23502 "$line ($a,3,'mint',1,NULL)"
reject 'duplicate event' 23505 "$refund ($a,1,2,1)"
reject 'missing line number' 23502 "$refund ($a,3,NULL,1)"
reject 'missing refund' 23502 "$refund ($a,3,1,NULL)"
for n in 0 -1; do
    reject 'invalid quantity' 23514 "$line ($a,3,'mint',$n,1)"
    reject 'invalid charge' 23514 "$line ($a,3,'mint',1,$n)"
    reject 'invalid refund' 23514 "$refund ($a,3,1,$n)"
done
reject 'early check' 23503 "BEGIN; $refund ($b,3,2,1); SET CONSTRAINTS ALL IMMEDIATE; ROLLBACK"
reject 'commit check' 23503 "BEGIN; $refund ($b,3,2,1); COMMIT"
expect 'retained refunds' 'SELECT count(*),sum(amount_cents) FROM refunds' '3|16'
reject 'manual gross' 428C9 'UPDATE lines SET gross_cents=0'
sql "UPDATE prices SET unit_cents=120 WHERE sku='$sku'"
totals='SELECT order_id,total_cents FROM order_totals ORDER BY order_id'
expect 'line snapshots' 'SELECT order_id,line_no,gross_cents FROM line_values ORDER BY order_id,line_no' "$a|1|$((qty * 75))
$a|2|5
$b|1|9"
expect 'snapshot totals' "$totals" "$a|$((qty * 75 + 5))
$b|9"
expect 'gross after another partial refund' "BEGIN; $refund ($a,3,1,1); $totals; ROLLBACK" "$a|$((qty * 75 + 5))
$b|9"
expect 'recomputed gross' "UPDATE lines SET qty=50000,unit_cents=70000
    WHERE order_id=$b RETURNING gross_cents" 3500000000
expect 'dependency' "SELECT DISTINCT d.refobjid::regclass,r.ev_class::regclass
    FROM pg_depend d JOIN pg_rewrite r ON d.classid='pg_rewrite'::regclass AND d.objid=r.oid
    WHERE d.refclassid='pg_class'::regclass AND d.refobjid='line_values'::regclass
    AND r.ev_class<>d.refobjid" 'line_values|order_totals'
reject restrict 2BP01 'DROP VIEW line_values RESTRICT'
expect 'cascade preview' "BEGIN; DROP VIEW line_values CASCADE;
    SELECT to_regclass('line_values') IS NULL,to_regclass('order_totals') IS NULL,
        (SELECT count(*) FROM orders),(SELECT count(*) FROM lines),(SELECT count(*) FROM refunds),
        (SELECT count(*) FROM prices); ROLLBACK" "t|t|$counts"
expect 'restored totals' "$totals" "$a|$((qty * 75 + 5))
$b|3500000000"
echo "Verified $release $site order model."
