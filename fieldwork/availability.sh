#!/bin/sh
. /fieldwork/cluster.sh
rows=${DRILL_ROWS:-32}
case "$rows" in
    0* | *[!0-9]*) exit 2 ;;
esac
[ "$rows" -ge 2 ] && [ "$rows" -le 10000 ] || exit 2

# The client trusts just one disposable self-signed certificate at a time.
for name in first second; do
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -noenc -days 1 \
        -subj "/CN=$name" -addext 'subjectAltName=IP:127.0.0.1' \
        -keyout "$work/$name.key" -out "$work/$name.crt"
    openssl x509 -in "$work/$name.crt" -noout -subject -fingerprint -sha256
done
install_certificate() {
    cp "$work/$1.key" "$work/server.key"
    cp "$work/$1.crt" "$work/server.crt"
}
install_certificate first
cat > "$cluster/pg_hba.conf" << CONFIG
local all postgres peer
local replication postgres peer
hostssl postgres clerk 127.0.0.1/32 scram-sha-256
CONFIG
cat >> "$cluster/postgresql.conf" << CONFIG
listen_addresses = '127.0.0.1'
ssl = on
ssl_cert_file = '$work/server.crt'
ssl_key_file = '$work/server.key'
CONFIG
pg_ctl -D "$cluster" -l "$work/log" -w restart
old=$(openssl rand -hex 24)
new=$(openssl rand -hex 24)
psql -Xq -v ON_ERROR_STOP=1 << SQL
CREATE ROLE clerk LOGIN PASSWORD '$old';
REVOKE ALL ON DATABASE postgres FROM PUBLIC;
GRANT CONNECT ON DATABASE postgres TO clerk;
CREATE TABLE charges(request_id integer PRIMARY KEY, cents integer NOT NULL);
GRANT SELECT, INSERT ON charges TO clerk;
SQL

client() {
    PGHOST=127.0.0.1 PGUSER=clerk PGSSLMODE=verify-full PGSSLROOTCERT="$work/$trust.crt" \
        PGPASSWORD="$password" PGPORT="$port" psql -XAtqw -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$1"
}
reject() {
    if client "$1" > "$work/rejection" 2>&1; then
        echo "Unexpected success: $1" >&2
        exit 1
    fi
    grep -F "$2" "$work/rejection" || {
        cat "$work/rejection"
        exit 1
    }
}
port=5432
password=$old
trust=first
client 'SELECT current_user,inet_server_port(),version FROM pg_stat_ssl WHERE pid=pg_backend_pid()'
[ "$(client "SELECT NOT (rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls)
    AND NOT has_database_privilege(current_database(),'CREATE,TEMP')
    AND NOT has_schema_privilege('public','CREATE')
    AND NOT has_table_privilege('charges','UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER,MAINTAIN')
    FROM pg_roles WHERE rolname=current_user")" = t ]
reject 'DELETE FROM charges' '42501'
reject 'CREATE TABLE extra(id int)' '42501'
client "INSERT INTO charges SELECT n,n*7 FROM generate_series(1,$rows)n"
echo "Clerk read and insert only on charges, $rows initial requests"

psql -Xq -v ON_ERROR_STOP=1 << SQL
ALTER ROLE clerk PASSWORD '$new';
SQL
reject 'SELECT 1' 'password authentication failed'
password=$new
client 'SELECT count(*) FROM charges'
install_certificate second
pg_ctl -D "$cluster" reload
trust=second
for attempt in $(seq 1 50); do
    if client 'SELECT current_user,inet_server_port(),version FROM pg_stat_ssl WHERE pid=pg_backend_pid()' 2> /dev/null; then break; fi
    sleep .1
done
trust=first
reject 'SELECT 1' 'certificate verify failed'
trust=second

standby() {
    pg_basebackup -D "$1" -X stream -R --checkpoint=fast
    pg_ctl -D "$1" -o "-p $2" -l "$work/log-$2" -w start
    await_sql "SELECT EXISTS(SELECT FROM pg_stat_replication WHERE state='streaming')"
}
catch_up() {
    target=$(sql 'SELECT pg_current_wal_flush_lsn()')
    PGPORT=$1 await_sql "SELECT pg_is_in_recovery() AND pg_last_wal_replay_lsn()>='$target'"
    echo "Standby $1 replayed through $target"
}
standby "$work/standby" 5433
# Simulate losing the reply after commit. Reuse the request ID on reconnect.
charge="INSERT INTO charges VALUES ($((rows + 1)),$(((rows + 1) * 7))) ON CONFLICT DO NOTHING"
client "$charge"
catch_up 5433
verify_copy
pg_ctl -D "$cluster" -m immediate -w stop
mv "$cluster" "$work/quarantined"
reject "$charge" 'Connection refused'
echo 'Old data directory quarantined and endpoint down. Promoting 5433.'
pg_ctl -D "$work/standby" -w promote
export PGPORT=5433
port=5433
[ "$(client 'SELECT NOT pg_is_in_recovery()')" = t ]
[ "$(client "SELECT cents FROM charges WHERE request_id=$((rows + 1))")" = "$(((rows + 1) * 7))" ]
echo "Confirmed request $((rows + 1)) survived promotion before retry"
client "$charge"
echo 'Reconnected and retried on 5433'
standby "$cluster" 5432
client "INSERT INTO charges VALUES ($((rows + 2)),$(((rows + 2) * 7)))"
catch_up 5432
port=5432
reject "$charge" '25006'
for port in 5433 5432; do
    [ "$(client "SELECT count(*) FROM charges FULL JOIN generate_series(1,$((rows + 2))) n
        ON request_id=n WHERE cents IS DISTINCT FROM n*7 OR request_id IS NULL")" = 0 ]
    [ "$(client 'SELECT count(DISTINCT request_id)=count(*) FROM charges')" = t ]
    echo "Port $port verified $((rows + 2)) charges, zero missing, extra, duplicate or incorrect effects"
done
