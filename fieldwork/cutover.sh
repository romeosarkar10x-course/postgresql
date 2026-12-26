#!/bin/bash
# Run only inside the isolated dual-version image from single.sh.
set -euo pipefail
[[ $(id -un) == postgres && $(ls /sys/class/net) == lo ]]
awk '$2 == "/" && $4 ~ /^ro,/ { root=1 }
     $2 == "/tmp" && $3 == "tmpfs" { scratch=1 }
     END { exit !(root && scratch) }' /proc/self/mounts
work=$(mktemp -d /tmp/cutover.XXXXXXXX)
cd "$work"
export PGHOST="$work" PGDATABASE=postgres PGUSER=postgres
method=$1
policy=$2
old=/usr/lib/postgresql/17/bin
new=/usr/lib/postgresql/18/bin
[[ $("$old/postgres" -V) == "postgres (PostgreSQL) 17.12 "* ]]
[[ $("$new/postgres" -V) == "postgres (PostgreSQL) 18.7 "* ]]
case "$method" in
    physical17) new=$old ;;
    physical18) old=$new ;;
esac
sql() {
    "$new/psql" -XqAtw -p "$1" -v ON_ERROR_STOP=1 -c "$2"
}
initialize() {
    "$1/initdb" -E UTF8 --no-locale --data-checksums -A trust -D "$2" > /dev/null
    cat >> "$2/postgresql.conf" << CONF
listen_addresses = ''
unix_socket_directories = '$work'
wal_level = logical
shared_buffers = '16MB'
CONF
}
start() {
    "$1/pg_ctl" -D "$2" -o "-p $3" -l "$2.log" -w start > /dev/null || {
        cat "$2.log"
        exit 1
    }
    [[ $(sql "$3" 'SHOW data_directory') == "$work/$2" ]]
}
stop() {
    "$1/pg_ctl" -D "$2" -m fast -w stop > /dev/null
}
route() {
    echo "$1" > next
    mv next route
}
# One outstanding payment, fresh connection per request. A fence acknowledgement
# means the previous request has finished and its receipt is on disk.
client() {
    local key=1 port receipt
    while true; do
        port=$(cat route)
        if [[ $port == stop ]]; then return; fi
        if [[ $port == pause ]]; then
            echo "$key" >> retries
        else
            receipt=$(PGUSER=checkout sql "$port" "INSERT INTO sales(request,tags)
                VALUES ($key,hstore('shop','café')) RETURNING request,id,tags->'shop'")
            echo "$receipt" >> ledger
            ((key += 1))
        fi
        sleep .04
    done
}
traffic() {
    local goal=$(($(wc -l < ledger) + 3))
    while (($(wc -l < ledger) < goal)); do
        kill -0 "$worker"
        sleep .05
    done
}
freeze() {
    begin=$(date +%s%3N)
    before=$(wc -l < retries)
    route pause
    while (($(wc -l < retries) == before)); do sleep .02; done
    sql "$1" 'ALTER ROLE checkout NOLOGIN'
    if PGUSER=checkout sql "$1" 'SELECT 1' 2> reject; then exit 1; fi
    grep -q 'not permitted to log in' reject
    [[ $(sql "$1" "SELECT count(*) FROM pg_stat_activity WHERE usename='checkout'") == 0 ]]
    reconcile "$1"
}
reconcile() {
    sql "$1" "SELECT request,id,tags->'shop' FROM sales ORDER BY request" > actual
    cmp ledger actual
}
resume() {
    sql "$1" 'ALTER ROLE checkout LOGIN'
    route "$1"
    echo "route=$1 paused_ms=$(($(date +%s%3N) - begin)) retries=$(($(wc -l < retries) - before))"
    traffic
}
inspect() {
    local port=$1 stats
    reconcile "$port"
    [[ $(sql "$port" "$versions") == "$baseline" ]]
    stats=$(sql "$port" "$statistics")
    sql "$port" 'ANALYZE sales'
    [[ $(sql "$port" "$statistics") == 1 ]]
    [[ $(sql "$port" 'SELECT last_value FROM sales_id_seq') -ge $high ]]
    echo "port=$port hstore|ICU=$baseline stats_before=$stats stats_after=1 sequence_floor=$high"
}

initialize "$old" source
start "$old" source 5432
sql 5432 "CREATE ROLE checkout LOGIN;
    CREATE EXTENSION hstore;
    CREATE COLLATION shop_order (provider=icu,locale='en');
    CREATE TABLE sales(id bigserial PRIMARY KEY, request int UNIQUE NOT NULL, tags hstore NOT NULL);
    CREATE INDEX by_shop ON sales (((tags->'shop') COLLATE shop_order));
    GRANT INSERT,SELECT ON sales TO checkout;
    GRANT USAGE ON SEQUENCE sales_id_seq TO checkout"
versions="SELECT extversion,collversion FROM pg_extension,pg_collation
    WHERE extname='hstore' AND collname='shop_order' AND collversion=pg_collation_actual_version(pg_collation.oid)"
statistics="SELECT count(*) FROM pg_stats WHERE tablename='sales' AND attname='request' AND n_distinct<>0"
baseline=$(sql 5432 "$versions")
[[ -n $baseline ]]
touch ledger retries
route 5432
client &
worker=$!
traffic
sql 5432 'ANALYZE sales'
echo "ready method=$method policy=$policy source=$(sql 5432 'SHOW server_version_num')"
case "$method" in
    physical*)
        "$old/pg_basebackup" -c fast -p 5432 -R -D target -X stream
        start "$new" target 5433
        sql 5433 'SELECT pg_wal_replay_pause()'
        until [[ $(sql 5433 'SELECT pg_get_wal_replay_pause_state()') == paused ]]; do sleep .05; done
        ;;
    *)
        initialize "$new" target
        if [[ $method != upgrade ]]; then
            start "$new" target 5433
            sql 5433 'CREATE ROLE checkout NOLOGIN'
        fi
        if [[ $method == logical ]]; then
            "$new/pg_dump" -p 5432 -s postgres | "$new/psql" -p 5433 -Xq -v ON_ERROR_STOP=1
            sql 5432 'CREATE PUBLICATION shop FOR TABLE sales'
            sql 5433 "CREATE SUBSCRIPTION shop CONNECTION 'host=$work port=5432 dbname=postgres user=postgres' PUBLICATION shop"
            until [[ $(sql 5433 "SELECT srsubstate FROM pg_subscription_rel") == r ]]; do sleep .05; done
            sql 5433 'ALTER SUBSCRIPTION shop DISABLE'
            until [[ $(sql 5433 'SELECT count(pid) FROM pg_stat_subscription') == 0 ]]; do sleep .05; done
        fi
        ;;
esac
traffic
freeze 5432
boundary=$(wc -l < ledger)
# Cancelled orders still consume IDs. Leave a gap even if a physical
# standby has replayed a sequence WAL record with preallocated values.
high=$(sql 5432 "SELECT setval('sales_id_seq', max(id)+100) FROM sales")
case "$method" in
    physical* | logical)
        lag=$((boundary - $(sql 5433 'SELECT count(*) FROM sales')))
        ((lag >= 3))
        if [[ $method == logical ]]; then
            sql 5433 'ALTER SUBSCRIPTION shop ENABLE'
        else
            fence=$(sql 5432 'SELECT pg_current_wal_flush_lsn()')
            sql 5433 'SELECT pg_wal_replay_resume()'
            until [[ $(sql 5433 "SELECT pg_last_wal_replay_lsn()>='$fence'") == t ]]; do sleep .05; done
        fi
        until [[ $(sql 5433 'SELECT count(*) FROM sales') == "$boundary" ]]; do sleep .05; done
        reconcile 5433
        echo "lag_rows=$lag remaining_rows=0"
        if [[ $method == logical ]]; then
            sql 5433 'DROP SUBSCRIPTION shop'
            [[ $(sql 5433 'SELECT last_value FROM sales_id_seq') -lt $high ]]
            sql 5433 "SELECT setval('sales_id_seq',$high)" > /dev/null
        else
            stop "$old" source
            "$new/pg_ctl" -D target -w promote
        fi
        ;;
    offline)
        "$new/pg_dump" -p 5432 -Fc -f sales.dump postgres
        "$new/pg_restore" -p 5433 -1 -d postgres sales.dump
        ;;
    upgrade)
        stop "$old" source
        upgrade=("$new/pg_upgrade" --copy -b "$old" -B "$new" -d "$work/source" -D "$work/target")
        "${upgrade[@]}" --check
        "${upgrade[@]}"
        start "$new" target 5433
        ;;
esac
inspect 5433
echo "candidate=$(sql 5433 'SHOW server_version_num') boundary=$boundary"
resume 5433
freeze 5433
[[ $(sql 5433 "SELECT min(id)>$high FROM sales WHERE request>$boundary") == t ]]
high=$(sql 5433 'SELECT last_value FROM sales_id_seq')
sql 5433 'COPY sales TO STDOUT' > all.rows
sql 5433 "COPY (SELECT * FROM sales WHERE request>$boundary) TO STDOUT" > delta.rows
stop "$new" target
case "$method" in physical* | upgrade) start "$old" source 5432 ;; esac
[[ $(sql 5432 'SELECT count(*) FROM sales') == "$boundary" ]]
echo "rollback missing=$(wc -l < delta.rows) target=offline"
case "$policy" in
    redirect)
        echo 'Unsafe redirect would lose acknowledged sales' >&2
        exit 1
        ;;
    replay) sql 5432 'COPY sales FROM STDIN' < delta.rows ;;
    replace) sql 5432 'BEGIN; TRUNCATE sales; COPY sales FROM STDIN; COMMIT' < all.rows ;;
esac
sql 5432 "SELECT setval('sales_id_seq',$high)" > /dev/null
inspect 5432
resume 5432
route stop
wait "$worker"
reconcile 5432
[[ $(sql 5432 "SELECT count(*)>=3 FROM sales WHERE id>$high") == t ]]
stop "$old" source
echo "Verified $method $policy receipts=$(wc -l < ledger) missing=0 duplicates=0."
