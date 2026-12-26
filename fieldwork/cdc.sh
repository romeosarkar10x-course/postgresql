#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
case "$site" in harbour) amount=35 ;; depot) amount=92 ;; esac
export PGOPTIONS='-c statement_timeout=20s'
sql "CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk"
PGUSER=clerk psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
[ "$(sql "SELECT bool_and(should_apply(saved,incoming) IS NOT DISTINCT FROM expected)
    FROM (VALUES (NULL::pg_lsn,'0/1'::pg_lsn,true),('0/F','0/10',true),('0/10','0/F',false),
                 ('1/0','1/0',false),('0/FFFFFFFF','1/0',true)) cases(saved,incoming,expected)")" = t ] || {
    echo 'Incorrect commit decision.'
    exit 1
}

echo 'wal_level = logical' >> "$cluster/postgresql.conf"
pg_ctl -D "$cluster" -l "$work/log" -m fast -w restart
verify_copy
sink=$work/standby
initdb -D "$sink" --no-locale -A trust > /dev/null
cat >> "$sink/postgresql.conf" << CONFIG
listen_addresses = ''
unix_socket_directories = '$work'
port = 5433
wal_retrieve_retry_interval = '200ms'
CONFIG
pg_ctl -D "$sink" -l "$work/sink.log" -w start
target() { PGPORT=5433 sql "$1"; }
[ "$(target "SELECT current_setting('data_directory')")" = "$sink" ]
target "CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk"
PGPORT=5433 PGUSER=clerk psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
target "CREATE TABLE applied(amount int);
        CREATE TABLE progress(saved pg_lsn); INSERT INTO progress VALUES (NULL);
        SELECT pg_replication_origin_create('till')"
sql "CREATE TABLE credits(amount int)"
sql "SELECT * FROM pg_create_logical_replication_slot('credits','test_decoding')"
sql "INSERT INTO credits VALUES ($amount),(9)"
sql "INSERT INTO credits VALUES (11),(12)"

# Peek one complete transaction. The fixture only accepts two integer inserts.
consume() {
    batch=$(sql "SELECT lsn,data FROM pg_logical_slot_peek_changes('credits',NULL,1,'include-xids','0')")
    [ "$(echo "$batch" | wc -l)" = 4 ]
    [ "$(echo "$batch" | head -1 | cut -d '|' -f2)" = BEGIN ]
    values=$(echo "$batch" | sed -n 's/^.*|table public.credits: INSERT: amount\[integer\]:\([0-9]*\)$/\1/p')
    [ "$(echo "$values" | wc -l)" = 2 ]
    first=$(echo "$values" | head -1)
    last=$(echo "$values" | tail -1)
    commit=$(echo "$batch" | tail -1 | sed -n 's/^\([0-9A-F]*\/[0-9A-F]*\)|COMMIT$/\1/p')
    [ -n "$commit" ]
    decision=$(target "SELECT should_apply(saved,'$commit') FROM progress")
    case "$decision" in
        t)
            begin="SELECT pg_replication_origin_session_setup('till');
                   BEGIN;
                   INSERT INTO applied VALUES ($first);"
            if [ "$1" = interrupt ]; then
                PGPORT=5433 open_writer "$begin"
                PGPORT=5433 await_sql "SELECT state='idle in transaction' AND query LIKE '%INSERT INTO applied%'
                    FROM pg_stat_activity WHERE application_name='writer'"
                kill -KILL "$writer"
                wait "$writer" || [ "$?" = 137 ]
                exec 3>&-
                PGPORT=5433 await_sql "SELECT NOT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='writer')"
                [ "$(target 'SELECT saved IS NULL AND NOT EXISTS(TABLE applied) FROM progress')" = t ]
                [ "$(target "SELECT coalesce(pg_replication_origin_progress('till',true),'0/0')='0/0'")" = t ]
                echo "interrupted=$commit visible=0 offset=null"
                return
            fi
            target "$begin INSERT INTO applied VALUES ($last);
                    UPDATE progress SET saved='$commit';
                    SELECT pg_replication_origin_xact_setup('$commit',now()); COMMIT;"
            echo "applied=$commit amounts=$first,$last"
            ;;
        f) echo "duplicate=$commit skipped=2" ;;
        *) exit 1 ;;
    esac
    [ "$(target "SELECT saved='$commit' AND saved=pg_replication_origin_progress('till',true) FROM progress")" = t ]
    if [ "$1" = acknowledge ]; then
        sql "SELECT count(*) FROM pg_logical_slot_get_changes('credits','$commit',NULL)"
        [ "$(sql "SELECT confirmed_flush_lsn='$commit' FROM pg_replication_slots WHERE slot_name='credits'")" = t ]
        echo "confirmed=$commit origin=$commit"
    fi
}
consume interrupt
consume unconfirmed
pg_ctl -D "$sink" -l "$work/sink.log" -m fast -w restart
consume acknowledge
consume acknowledge
[ "$(target 'SELECT amount FROM applied ORDER BY amount')" = "$(sql 'SELECT amount FROM credits ORDER BY amount')" ]
sql "SELECT pg_drop_replication_slot('credits')"

# Replicate a projection into partitions with different boundaries and names.
sql "CREATE TABLE sales(id serial, shop int, amount int, private text DEFAULT 'secret',
                        PRIMARY KEY(shop,id)) PARTITION BY LIST(shop);
     CREATE TABLE east PARTITION OF sales FOR VALUES IN (1);
     CREATE TABLE west PARTITION OF sales FOR VALUES IN (2);
     INSERT INTO sales(shop,amount) VALUES (1,$amount),(2,20);
     CREATE PUBLICATION till FOR TABLE sales(id,shop,amount) WHERE (shop=1)
       WITH (publish_via_partition_root=true)"
target "CREATE TABLE sales(id serial, shop int, amount int, private text DEFAULT 'local',
                           PRIMARY KEY(shop,id)) PARTITION BY RANGE(id);
        CREATE TABLE early PARTITION OF sales FOR VALUES FROM (1) TO (3);
        CREATE TABLE late PARTITION OF sales DEFAULT"
target "CREATE SUBSCRIPTION till CONNECTION 'host=$work port=5432 user=postgres dbname=postgres'
        PUBLICATION till WITH (disable_on_error=true)"
PGPORT=5433 await_sql "SELECT count(*)=1 AND bool_and(srsubstate='r') FROM pg_subscription_rel"
[ "$(target 'SELECT tableoid::regclass,* FROM sales')" = "early|1|1|$amount|local" ]
echo 'initial=1 hidden=2 private=local partition=early'
sql "ALTER TABLE east REPLICA IDENTITY NOTHING"
if sql "UPDATE sales SET amount=0 WHERE shop=1" 2> "$work/error"; then exit 1; fi
grep 'replica identity' "$work/error"
sql "ALTER TABLE east REPLICA IDENTITY DEFAULT;
     UPDATE sales SET shop=2 WHERE id=1;
     UPDATE sales SET shop=1 WHERE id=2;
     UPDATE sales SET amount=21 WHERE id=2"
PGPORT=5433 await_sql "SELECT count(*)=1 AND bool_and(id=2 AND amount=21) FROM sales"
echo 'identity=restored removed=1 admitted=2 amount=21'

blocked() {
    PGPORT=5433 await_sql "SELECT NOT subenabled FROM pg_subscription WHERE subname='till'"
    grep -F "$1" "$work/sink.log" || {
        tail -15 "$work/sink.log"
        exit 1
    }
}
sql "ALTER TABLE sales ADD COLUMN fee int;
     ALTER PUBLICATION till SET TABLE sales(id,shop,amount,fee) WHERE (shop=1);
     INSERT INTO sales(shop,amount,fee) VALUES (1,30,3)"
blocked 'missing replicated column'
[ "$(target 'SELECT count(*) FROM sales')" = 1 ]
target "ALTER TABLE sales ADD COLUMN fee int"
target "ALTER SUBSCRIPTION till ENABLE"
PGPORT=5433 await_sql "SELECT fee=3 AND tableoid='late'::regclass FROM sales WHERE id=3"
echo 'schema=repaired id=3 partition=late'
target "INSERT INTO sales(id,shop,amount) VALUES (4,1,999)"
sql "UPDATE sales SET fee=2 WHERE id=2; INSERT INTO sales(shop,amount,fee) VALUES (1,40,4)"
case "$release" in
    17.12) blocked 'duplicate key value violates unique constraint' ;;
    18.7) blocked 'conflict=insert_exists' ;;
esac
[ "$(target 'SELECT fee IS NULL FROM sales WHERE id=2')" = t ]
[ "$(target 'DELETE FROM sales WHERE id=4 RETURNING amount')" = 999 ]
target "ALTER SUBSCRIPTION till ENABLE"
PGPORT=5433 await_sql "SELECT amount=40 FROM sales WHERE id=4"
[ "$(target 'SELECT last_value,is_called FROM sales_id_seq')" = '1|f' ]
high=$(sql 'SELECT last_value FROM sales_id_seq')
[ "$high" = 4 ]
[ "$(target "SELECT setval('sales_id_seq',$high)")" = 4 ]
[ "$(target "SELECT nextval('sales_id_seq')")" = 5 ]
[ "$(target 'SELECT bool_and(private=$$local$$) FROM sales')" = t ]
rows='SELECT id,shop,amount,fee FROM sales'
expected=$(sql "$rows WHERE shop=1 ORDER BY id")
[ "$(target "$rows ORDER BY id")" = "$expected" ]
echo "$expected"
echo "Verified $release $site conflict=999 replayed=40 sequence=1->5."
