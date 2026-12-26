#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
case "$site" in
    harbour) ticket=401 units=257 bytes=65543 orphans=1 ;;
    depot) ticket=902 units=65539 bytes=131101 orphans=3 ;;
    *) exit 2 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "$release $site ticket=$ticket units=$units bytes=$bytes"
password=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
sql "CREATE ROLE reader;
     CREATE ROLE courier LOGIN NOINHERIT PASSWORD '$password';
     GRANT reader TO courier;
     CREATE TABLE tickets(id int PRIMARY KEY, units int);
     INSERT INTO tickets VALUES (1,0),($ticket,$units);
     GRANT SELECT ON tickets TO courier;
     CREATE TABLE effects(id int PRIMARY KEY);
     CREATE TABLE attachments(blob oid);
     CREATE TABLE archive(blob oid);
     GRANT SELECT,INSERT ON effects,attachments,archive TO courier;
     GRANT DELETE ON attachments TO courier;
     GRANT CREATE ON SCHEMA public TO courier"
printf 'local all courier scram-sha-256\nlocal all postgres trust\n' > "$cluster/pg_hba.conf"
pg_ctl -D "$cluster" -l "$work/log" -w restart > /dev/null
export PGPASSWORD=$password PGUSER=courier
psql -Xq -v ON_ERROR_STOP=1 -f /answer.sql
/clients/client "$ticket" "$units" "$bytes"
embedded=$(/clients/embedded "$ticket")
echo "$embedded"
[ "$embedded" = "embedded $units" ]
[ "$(sql 'SELECT array_agg(id ORDER BY id) FROM effects')" = '{7,8}' ]
live=$(sql 'SELECT blob FROM attachments')
[ "$(sql "SELECT length(lo_get($live))")" = "$bytes" ]
# One object has a second reference. Dropping an attachment leaves its bytes behind.
spare=$(sql "SELECT lo_from_bytea(0,'keep')")
sql "INSERT INTO attachments VALUES ($spare),(NULL);
     INSERT INTO archive VALUES ($spare)"
grade() {
    got=$(sql "SELECT coalesce(blob::text, 'NULL') FROM garbage ORDER BY blob")
    [ "$got" = "$1" ] || {
        echo 'Expected only unreferenced large objects.'
        exit 1
    }
}
grade ''
lost=$(sql "INSERT INTO attachments SELECT lo_from_bytea(0,'lost') FROM generate_series(1,$orphans) RETURNING blob" | sort -n)
sql "DELETE FROM attachments WHERE blob IS NOT NULL AND blob <> $live"
grade "$lost"
echo "unreferenced before cleanup: $orphans"
sql 'SELECT lo_unlink(blob) FROM garbage'
grade ''
[ "$(sql 'SELECT count(*) FROM pg_largeobject_metadata')" = 2 ]
[ "$(sql "SELECT length(lo_get($live)),lo_get($spare)=bytea 'keep'")" = "$bytes|t" ]
echo "Verified $release $site libpq."
