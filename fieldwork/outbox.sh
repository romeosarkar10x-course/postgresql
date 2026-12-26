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
LD_LIBRARY_PATH=/runtime /node /outbox.cjs "$units"
pg_ctl -D "$cluster" -l "$work/log" -m immediate -w restart > /dev/null
verify_copy
[ "$(sql 'SELECT event,units FROM orders ORDER BY event')" = "1|$units
2|-1
3|5" ]
[ "$(sql 'SELECT stage,event,units,attempt,state,deadline IS NULL FROM jobs ORDER BY stage DESC,event,id')" = "publish|1|$units|3|done|t
publish|2|-1|1|done|t
publish|3|5|1|done|t
consume|1|$units|3|done|t
consume|1|$units|1|done|t
consume|2|-1|2|dead|t
consume|3|5|2|done|t" ]
[ "$(sql 'SELECT event,units FROM receipts ORDER BY event')" = "1|$units
3|5" ]
[ "$(sql 'SELECT units FROM stock')" = "$((units + 5))" ]
echo "Verified $release $site outbox after crash recovery."
