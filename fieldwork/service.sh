#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
pg_ctl -D "$cluster" -l "$work/log" -o '-c max_connections=4 -c superuser_reserved_connections=1' -w restart > /dev/null
verify_copy
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
sql 'CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk'
LD_LIBRARY_PATH=/runtime /node /service.cjs "$site"
[ "$(sql "SELECT count(*) FROM pg_stat_activity WHERE usename='clerk'")" = 0 ]
echo "Verified $release $site service."
