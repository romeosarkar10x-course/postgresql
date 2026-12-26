#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
standby=$work/standby
pg_ctl -D "$cluster" -w stop
case "$site" in
    harbour) hints=on method=rewind ;;
    depot) hints=off method=reseed ;;
esac
if [ "$lab_major" = 18 ]; then pg_checksums --disable -D "$cluster"; fi
cat >> "$cluster/postgresql.conf" << CONFIG
listen_addresses = '127.0.0.1'
wal_log_hints = $hints
wal_keep_size = '96MB'
wal_retrieve_retry_interval = '250ms'
CONFIG
pg_ctl -D "$cluster" -l "$work/log" -w start
[ "$(sql 'SHOW data_checksums; SHOW wal_log_hints; SHOW full_page_writes' | paste -sd,)" = "off,$hints,on" ]
sql "CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk;
     CREATE TABLE sales(id int PRIMARY KEY, cents int NOT NULL)"
PGUSER=clerk psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
[ "$(sql "SELECT bool_and(promote_ok(fenced,reachable) IS NOT DISTINCT FROM
    (fenced IS TRUE AND reachable IS FALSE))
    FROM unnest(ARRAY[true,false,NULL]) f(fenced)
    CROSS JOIN unnest(ARRAY[true,false,NULL]) r(reachable)")" = t ] || {
    echo 'Unsafe or unavailable promotion decision.' >&2
    exit 1
}

# One TCP link for WAL only. The till and the fencing controller bypass it.
link() {
    perl -MIO::Socket::INET -MIO::Select -e '
        my $listener = IO::Socket::INET->new(LocalAddr=>"127.0.0.1", LocalPort=>5440,
            Listen=>1, ReuseAddr=>1) or die $!;
        while (my $client = $listener->accept) {
            my $server = IO::Socket::INET->new(PeerAddr=>"127.0.0.1", PeerPort=>$ARGV[0]) or die $!;
            my $pair = IO::Select->new($client, $server);
            FORWARD: while (1) {
                for my $in ($pair->can_read) {
                    my $out = $in == $client ? $server : $client;
                    sysread($in, my $data, 65536) or last FORWARD;
                    while (length $data) {
                        my $n = syswrite($out, $data) or die $!;
                        substr($data, 0, $n, "");
                    }
                }
            }
        }
    ' "$1" &
    relay=$!
}
follow() {
    touch "$1/standby.signal"
    cat >> "$1/postgresql.conf" << CONFIG
port = $2
primary_conninfo = 'host=127.0.0.1 port=5440 user=postgres application_name=follower'
CONFIG
    pg_ctl -D "$1" -l "$work/$2.log" -w start
    PGPORT=$2 await_sql "SELECT EXISTS(SELECT FROM pg_stat_wal_receiver WHERE status='streaming' AND received_tli=$3)"
}
sale() {
    PGPORT=$1 sql "INSERT INTO sales VALUES ($2,$3)"
    echo "$2,$3" >> "$work/ledger"
    echo "ack=$2 cents=$3 port=$1"
}
rows='COPY (SELECT * FROM sales ORDER BY id) TO STDOUT CSV'
pg_basebackup -D "$standby" -X stream --checkpoint=fast
link 5432
follow "$standby" 5433 1
sale 5432 1 150
PGPORT=5433 await_sql 'SELECT count(*)=1 FROM sales'
start=$(date +%s%3N)
kill "$relay"
wait "$relay" 2> /dev/null || [ "$?" = 143 ]
await_sql 'SELECT count(*)=0 FROM pg_stat_replication'
PGPORT=5433 await_sql 'SELECT count(*)=0 FROM pg_stat_wal_receiver'
for attempt in $(seq 1 100); do
    if grep -q "Connection refused" "$work/5433.log"; then break; fi
    sleep .05
done
grep -m1 "Connection refused" "$work/5433.log"
sale 5432 2 275
old=$(sql 'SELECT pg_current_wal_flush_lsn()')
fork=$(PGPORT=5433 sql 'SELECT pg_last_wal_replay_lsn()')
[ "$(PGPORT=5433 sql "SELECT pg_is_in_recovery() AND '$fork'::pg_lsn < '$old' AND count(*)=1 FROM sales")" = t ]
[ "$(sql 'SELECT timeline_id FROM pg_control_checkpoint()')" = 1 ]
[ "$(PGPORT=5433 sql 'SELECT promote_ok(false,true)')" = f ]
echo "partition old_tli=1 old_flush=$old replay=$fork promote=false"

# Sole supervisor, no restart policy. Stop the old postmaster and check independently.
pg_ctl -D "$cluster" -w -m fast stop
status=0
pg_ctl -D "$cluster" status || status=$?
[ "$status" = 3 ]
status=0
pg_isready -p 5432 || status=$?
[ "$status" = 2 ]
[ "$(PGPORT=5433 sql 'SELECT promote_ok(true,false) AND pg_is_in_recovery()')" = t ]
echo 'fenced=stopped old_endpoint=no-response promote=true'
pg_ctl -D "$standby" -w promote
new() { PGPORT=5433 sql "$1"; }
new 'CHECKPOINT'
[ "$(new 'SELECT timeline_id FROM pg_control_checkpoint()')" = 2 ]
[ "$(awk '$1==1 {print $2}' "$standby/pg_wal/00000002.history")" = "$fork" ]
echo "new_tli=2 parent=1 fork=$fork"
sale 5433 3 390
echo "manual elapsed_ms=$(($(date +%s%3N) - start))"
new "$rows" > "$work/survived"
[ "$(cat "$work/survived")" = "$(sed -n '1p;3p' "$work/ledger")" ]
echo "missing=$(sed -n '2p' "$work/ledger")"
source_conn="host=$work port=5433 dbname=postgres user=postgres"
rewind() { pg_rewind -D "$cluster" --source-server="$source_conn" "$@"; }
if [ "$method" = rewind ]; then
    rewind
else
    if rewind --dry-run > "$work/rejection" 2>&1; then exit 1; fi
    grep 'wal_log_hints' "$work/rejection"
    mv "$cluster" "$work/quarantine"
    PGPORT=5433 pg_basebackup -D "$cluster" -X stream --checkpoint=fast
fi
echo "checksums=off hints=$hints rejoin=$method"
link 5433
follow "$cluster" 5432 2
if psql -Xq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c 'INSERT INTO sales VALUES (4,425)' > "$work/probe" 2>&1; then exit 1; fi
grep '25006:' "$work/probe"
sale 5433 4 425
# Import acknowledged requests and retry twice under the original keys.
for attempt in 1 2; do
    new "CREATE TEMP TABLE requests (LIKE sales);
        COPY requests FROM '$work/ledger' CSV;
        INSERT INTO sales SELECT * FROM requests ON CONFLICT (id) DO NOTHING RETURNING id" > "$work/retried"
    case "$attempt" in
        1) [ "$(cat "$work/retried")" = 2 ] ;;
        2) [ ! -s "$work/retried" ] ;;
    esac
done
mark=$(new 'SELECT pg_current_wal_flush_lsn()')
await_sql "SELECT pg_is_in_recovery() AND pg_last_wal_replay_lsn()>='$mark'"
for port in 5432 5433; do
    [ "$(PGPORT=$port sql "$rows")" = "$(cat "$work/ledger")" ]
done
echo "Verified $release $site writer=5433 replica=5432 retries=1,0 ledger=1,2,3,4."
