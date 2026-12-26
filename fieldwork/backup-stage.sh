#!/bin/sh
# One disposable container per stage. stdout from the source carries only its failure time.
set -eu
umask 077
[ "$(id -un)" = postgres ] && [ "$(ls /sys/class/net)" = lo ] || exit 1
release=${BACKUP_RELEASE:-17.12}
fault=${BACKUP_FAULT:-none}
store=/var/lib/postgresql/data
if [ "$release" = 18.7 ]; then store=/var/lib/postgresql; fi
access=ro
if [ "$1" = source ] || [ "$1" = custodian ]; then access=rw; fi
awk -v access="$access" -v path="$store" -v role="$1" '$2 == "/" && $4 ~ /^ro,/ { root=1 }
     $2 == "/tmp" && $3 == "tmpfs" { scratch=1 }
     $3 == "tmpfs" && index($4, access ",") == 1 {
         if ($2 == path) store=1
         if ($2 == "/run/postgresql" || $2 == "/var/run/postgresql") key=1
     }
     END { exit !(root && scratch && store && (role=="source" ? !key : key)) }' /proc/self/mounts || exit 1
cd "$(mktemp -d /tmp/backup.XXXXXXXX)"
export PGHOST=/tmp PGDATABASE=postgres PGUSER=postgres GNUPGHOME="$PWD/gnupg"
mkdir "$GNUPGHOME"
key=/var/run/postgresql/escrow
sql() { psql -XAtq -v ON_ERROR_STOP=1 -c "$1"; }
start() {
    pg_ctl -D data -l server.log -o "-k /tmp -h ''" -w start > /dev/null || {
        cat server.log >&2
        exit 1
    }
    [ "$(PGUSER="${1:-postgres}" sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
    [ "$(PGUSER="${1:-postgres}" sql 'SHOW data_directory')" = "$PWD/data" ]
    [ "$(PGUSER="${1:-postgres}" sql 'SELECT inet_server_addr() IS NULL')" = t ]
}
digest() {
    PGUSER=clerk sql "SELECT encode(sha256(convert_to(
        string_agg(row_to_json(o)::text, E'\n' ORDER BY id), 'UTF8')), 'hex') FROM orders o"
}
snapshot() {
    generation=$1
    shift
    tar -czf snapshot.tar.gz "$@"
    gpg --quiet --batch --recipient-file "$store/public" --output "$store/$generation.gpg" --encrypt snapshot.tar.gz
    test -s "$store/$generation.gpg"
}
now() { date +%s%3N; }
if [ "$1" = custodian ]; then
    gpg --quiet --batch --passphrase '' --quick-gen-key recovery rsa2048 encr 0
    gpg --batch --export recovery > "$store/public"
    gpg --batch --export-secret-keys recovery > "$key"
    test -s "$key" && test -s "$store/public" || exit 1
    echo 'Escrow ready. Only the public key goes to the source.'
    exit
fi
if [ "$1" = source ]; then
    test ! -e "$key"
    initdb -D data --no-locale -A trust > /dev/null
    mkdir "$store/wal"
    cat >> data/postgresql.conf << CONFIG
archive_mode = on
archive_command = 'gpg --batch --yes --quiet --recipient-file "$store/public" --encrypt --output "$store/wal/%f.tmp" "%p" && ln "$store/wal/%f.tmp" "$store/wal/%f.gpg" && rm "$store/wal/%f.tmp"'
CONFIG
    start
    sql "CREATE ROLE clerk LOGIN;
         CREATE TABLE orders (id serial PRIMARY KEY, cents int NOT NULL CHECK (cents > 0),
           booked_ms bigint DEFAULT floor(extract(epoch FROM clock_timestamp()) * 1000));
         GRANT SELECT ON orders TO clerk"
    pg_dumpall --globals-only -f roles.sql
    pg_dump -Fc -f orders.dump
    snapshot oldest orders.dump roles.sql
    sql "INSERT INTO orders(cents) VALUES (1)"
    digest > previous.sha
    pg_dump -Fc -f orders.dump
    snapshot previous orders.dump roles.sql previous.sha

    sql "INSERT INTO orders(cents) SELECT i FROM generate_series(2,$DRILL_ROWS) i"
    digest > logical.sha
    pg_dump -Fc -f orders.dump
    pg_basebackup -D base -X stream --checkpoint=fast
    sql "INSERT INTO orders(cents) VALUES ($DRILL_ROWS+1)"
    digest > physical.sha
    sql "SELECT 'dispatch_lsn=' || pg_create_restore_point('dispatch')" >&2
    segment=$(sql 'SELECT pg_walfile_name(pg_current_wal_insert_lsn())')
    sql "SELECT 'switch_lsn=' || pg_switch_wal()" >&2
    for attempt in $(seq 1 100); do
        [ -f "data/pg_wal/archive_status/$segment.done" ] && break
        sleep .1
    done
    test -f "data/pg_wal/archive_status/$segment.done"
    test -s "$store/wal/$segment.gpg"
    snapshot current orders.dump roles.sql base logical.sha physical.sha
    if [ "$fault" = missing-dump ]; then rm "$store/current.gpg"; fi
    for generation in previous current; do
        if [ ! -s "$store/$generation.gpg" ]; then
            test -s "$store/oldest.gpg"
            echo "Retention blocked. Missing $generation. Oldest preserved." >&2
            exit 1
        fi
    done
    rm "$store/oldest.gpg"
    test ! -e "$store/oldest.gpg"
    echo "Retained previous and current. Expired oldest. Archived encrypted WAL $segment." >&2
    if [ "$fault" = delayed ]; then sleep 6; fi
    sql "INSERT INTO orders(cents) VALUES ($DRILL_ROWS+2)"
    now
    exit
fi

if [ "$fault" = wrong-key ]; then
    gpg --quiet --batch --passphrase '' --quick-gen-key unrelated rsa2048 encr 0
else
    gpg --quiet --batch --import "$key"
fi
decrypt() {
    if ! gpg --quiet --batch --output "$2" --decrypt "$1"; then
        echo "Cannot decrypt ${1##*/} with recovery key." >&2
        exit 1
    fi
}
decrypt "$store/current.gpg" snapshot.tar.gz
echo "$release $1 recovered escrow key and decrypted current."
case "$1" in
    logical)
        tar -xzf snapshot.tar.gz orders.dump roles.sql logical.sha
        initdb -D data --no-locale -A trust -U loader > /dev/null
        start loader
        psql -Xq -U loader -v ON_ERROR_STOP=1 -f roles.sql
        pg_restore --exit-on-error -d postgres orders.dump
        decrypt "$store/previous.gpg" previous.tar.gz
        tar -xzf previous.tar.gz orders.dump previous.sha
        createdb fallback
        pg_restore --exit-on-error -d fallback orders.dump
        [ "$(PGDATABASE=fallback digest)" = "$(cat previous.sha)" ]
        echo 'Previous encrypted dump restored and checked.'
        expected=$DRILL_ROWS
        ;;
    physical)
        tar -xzf snapshot.tar.gz base physical.sha
        mkdir wal
        for file in "$store"/wal/*.gpg; do
            name=${file##*/}
            decrypt "$file" "wal/${name%.gpg}"
        done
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

if [ "$fault" = changed-row ]; then sql 'UPDATE orders SET booked_ms=booked_ms-1 WHERE id=1'; fi
if [ "$(digest)" != "$(cat "$1.sha")" ]; then
    echo "$1 row digest mismatch." >&2
    exit 1
fi
[ "$(PGUSER=clerk sql "SELECT rolcanlogin AND NOT rolsuper AND has_table_privilege('orders','SELECT')
          AND NOT has_table_privilege('orders','INSERT,UPDATE,DELETE,TRUNCATE')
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
[ "$loss" -ge 0 ] && [ "$elapsed" -ge 0 ] || exit 1
rpo=met
rto=met
[ "$loss" -le 5000 ] || rpo=missed
[ "$elapsed" -le 30000 ] || rto=missed
echo "$1 clerk_rows=$expected total_cents=$((expected * (expected + 1) / 2)) constraints=passed digest=passed next_id=$next lost_orders=$((DRILL_ROWS + 2 - expected)) loss_window_ms=$loss RPO=$rpo elapsed_ms=$elapsed RTO=$rto"
