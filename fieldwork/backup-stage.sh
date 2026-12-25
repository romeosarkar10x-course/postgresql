#!/bin/sh
# One disposable container per stage. stdout from the source carries only its failure time.
set -eu
umask 077
[ "$(id -un)" = postgres ] && [ "$(ls /sys/class/net)" = lo ] || exit 1
access=ro
if [ "$1" = source ]; then access=rw; fi
awk -v access="$access" '$2 == "/" && $4 ~ /^ro,/ { root=1 }
     $2 == "/tmp" && $3 == "tmpfs" { scratch=1 }
     $3 == "tmpfs" && index($4, access ",") == 1 {
         if ($2 == "/var/lib/postgresql/data") store=1
         if ($2 == "/run/postgresql" || $2 == "/var/run/postgresql") key=1
     }
     END { exit !(root && scratch && store && key) }' /proc/self/mounts || exit 1
cd "$(mktemp -d /tmp/backup.XXXXXXXX)"
export PGHOST=/tmp PGDATABASE=postgres PGUSER=postgres GNUPGHOME="$PWD/gnupg"
mkdir "$GNUPGHOME"
store=/var/lib/postgresql/data
key=/var/run/postgresql/escrow
sql() { psql -XAtq -v ON_ERROR_STOP=1 -c "$1"; }
start() {
    pg_ctl -D data -l server.log -o "-k /tmp -h ''" -w start > /dev/null || {
        cat server.log >&2
        exit 1
    }
    [ "$(PGUSER="${1:-postgres}" sql 'SHOW data_directory')" = "$PWD/data" ]
    [ "$(PGUSER="${1:-postgres}" sql 'SELECT inet_server_addr() IS NULL')" = t ]
}
crypt() {
    gpg --quiet --batch --pinentry-mode loopback --passphrase-file "$key" "$@"
}
snapshot() {
    tar -czf snapshot.tar.gz "$@"
    crypt --output "$store/$generation.gpg" --symmetric snapshot.tar.gz
    test -s "$store/$generation.gpg"
}
now() { date +%s%3N; }
if [ "$1" = source ]; then
    openssl rand -hex 32 > "$key"
    initdb -D data --no-locale -A trust > /dev/null
    mkdir wal
    cat >> data/postgresql.conf << CONFIG
archive_mode = on
archive_command = 'cp "%p" "$PWD/wal/%f"'
CONFIG
    start
    sql "CREATE ROLE clerk LOGIN;
         CREATE TABLE orders (id serial PRIMARY KEY, cents int NOT NULL CHECK (cents > 0),
           booked_ms bigint DEFAULT floor(extract(epoch FROM clock_timestamp()) * 1000));
         GRANT SELECT ON orders TO clerk"
    generation=previous
    pg_dump -Fc -f orders.dump
    snapshot orders.dump

    sql "INSERT INTO orders(cents) SELECT i FROM generate_series(1,$DRILL_ROWS) i"
    pg_dumpall --roles-only -f roles.sql
    pg_dump -Fc -f orders.dump
    pg_basebackup -D base -X stream --checkpoint=fast
    sql "INSERT INTO orders(cents) VALUES ($DRILL_ROWS+1)"
    sql "SELECT 'dispatch_lsn=' || pg_create_restore_point('dispatch')" >&2
    segment=$(sql 'SELECT pg_walfile_name(pg_current_wal_insert_lsn())')
    sql "SELECT 'switch_lsn=' || pg_switch_wal()" >&2
    for attempt in $(seq 1 100); do
        [ -f "data/pg_wal/archive_status/$segment.done" ] && break
        sleep .1
    done
    test -f "data/pg_wal/archive_status/$segment.done"
    generation=current
    snapshot orders.dump roles.sql base wal
    rm "$store/previous.gpg"
    test ! -e "$store/previous.gpg"
    echo "Retained current encrypted bundle including WAL $segment. Expired previous dump." >&2
    sql "INSERT INTO orders(cents) VALUES ($DRILL_ROWS+2)"
    now
    exit
fi

crypt --output snapshot.tar.gz --decrypt "$store/current.gpg"
case "$1" in
    logical)
        tar -xzf snapshot.tar.gz orders.dump roles.sql
        initdb -D data --no-locale -A trust -U loader > /dev/null
        start loader
        psql -Xq -U loader -v ON_ERROR_STOP=1 -f roles.sql
        pg_restore --exit-on-error -d postgres orders.dump
        expected=$DRILL_ROWS
        ;;
    physical)
        tar -xzf snapshot.tar.gz base wal
        pg_verifybackup base
        mv base data
        cat >> data/postgresql.conf << CONFIG
archive_mode = off
restore_command = 'cp "$PWD/wal/%f" "%p"'
recovery_target_name = 'dispatch'
recovery_target_action = 'promote'
CONFIG
        touch data/recovery.signal
        start
        for attempt in $(seq 1 100); do
            [ "$(sql 'SELECT pg_is_in_recovery()')" = f ] && break
            sleep .1
        done
        [ "$(sql 'SELECT pg_is_in_recovery()')" = f ]
        expected=$((DRILL_ROWS + 1))
        ;;
    *) exit 2 ;;
esac

[ "$(PGUSER=clerk sql "SELECT NOT rolsuper AND NOT has_table_privilege('orders','INSERT')
          FROM pg_roles WHERE rolname=current_user")" = t ]
readout=$(PGUSER=clerk sql 'SELECT count(*), sum(cents), bool_and(id=cents AND id>0), max(booked_ms) FROM orders')
[ "${readout%|*}" = "$expected|$((expected * (expected + 1) / 2))|t" ]
sql "DO \$\$ BEGIN
       INSERT INTO orders(id,cents) VALUES (1,1);
       RAISE EXCEPTION 'duplicate accepted';
     EXCEPTION WHEN unique_violation THEN NULL; END \$\$;
     DO \$\$ BEGIN
       INSERT INTO orders(id,cents) VALUES (0,0);
       RAISE EXCEPTION 'invalid amount accepted';
     EXCEPTION WHEN check_violation THEN NULL; END \$\$;"
next=$(sql 'INSERT INTO orders(cents) VALUES (1) RETURNING id')
[ "$next" -gt "$expected" ]
loss=$(($2 - ${readout##*|}))
elapsed=$(($(now) - $2))
rpo=met
rto=met
[ "$loss" -le 5000 ] || rpo=missed
[ "$elapsed" -le 30000 ] || rto=missed
echo "$1 clerk_rows=$expected total_cents=$((expected * (expected + 1) / 2)) constraints=passed next_id=$next lost_orders=$((DRILL_ROWS + 2 - expected)) loss_window_ms=$loss RPO=$rpo elapsed_ms=$elapsed RTO=$rto"
