#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
sql 'CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk'
case "$site" in
    harbour) units=3 ;;
    depot) units=8 ;;
esac
LD_LIBRARY_PATH=/runtime /node /replay.cjs "$site" "$units"
# Recover from WAL and inspect the primary independently of the request code.
pg_ctl -D "$cluster" -l "$work/log" -m immediate -w restart > /dev/null
verify_copy
[ "$(sql 'SELECT remaining,revision FROM stock')" = "$((100 - units - 2))|5" ]
[ "$(sql 'SELECT id,units FROM receipts ORDER BY id')" = "$site-lost|$units
$site-retry|2" ]
echo "Verified $release $site replay after crash recovery."
