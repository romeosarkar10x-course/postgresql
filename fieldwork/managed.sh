#!/bin/sh
lab_major=${1%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$1" ]
echo "Managed incident $1 $2"
# Only the simulator provisions the databases, disconnects a client and injects damage.
sql "CREATE ROLE till LOGIN;
CREATE ROLE exporter LOGIN;
CREATE ROLE observer LOGIN IN ROLE pg_read_all_stats;
CREATE ROLE recovery LOGIN"
createdb -O recovery candidate
sql "CREATE TABLE sales(id int PRIMARY KEY, cents int NOT NULL CHECK(cents>0));
GRANT SELECT, INSERT ON sales TO till;
GRANT SELECT ON sales TO exporter"
if psql -Xq -U exporter -v VERBOSITY=verbose -c "SELECT pg_read_file('PG_VERSION')" 2> "$work/error"; then exit 1; fi
grep 'ERROR:  42501:' "$work/error"

snapshot="SELECT id,cents FROM sales ORDER BY id"
PGUSER=till sql 'INSERT INTO sales VALUES(1,350)'
# Independent payment receipts survive the outage. A count alone cannot prove the amounts.
printf '1|350\n2|720\n' > "$work/receipts"
PGUSER=till open_writer 'BEGIN; INSERT INTO sales VALUES(2,720);'
pg_dump -U exporter -Fc -t public.sales -f "$work/sales.dump" postgres
finish_writer 'COMMIT;'
PGUSER=till sql "$snapshot" > "$work/live"
diff "$work/receipts" "$work/live"
echo 'Export complete. Acknowledged sales=2'

PGUSER=till open_writer 'BEGIN; INSERT INTO sales VALUES(3,110);'
clients="SELECT count(*) FROM pg_stat_activity WHERE usename='till' AND application_name='writer' AND state='idle in transaction'"
before=$(PGUSER=observer sql "$clients")
[ "$before" = 1 ]
echo 'Simulated RDS event: Multi-AZ failover'
[ "$(sql "SELECT pg_terminate_backend(pid,5000) FROM pg_stat_activity WHERE usename='till' AND application_name='writer'")" = t ]
exec 3>&-
wait "$writer" || true
await_sql "SELECT ($clients)=0"
after=$(PGUSER=observer sql "$clients")
echo "Idle checkout transactions $before -> $after"
# Separate operator error during the incident, never attributed to failover.
if [ "$2" != reconnect ]; then sql 'DELETE FROM sales WHERE id=1'; fi
PGUSER=till sql "$snapshot" > "$work/live"
cat "$work/live"
if cmp -s "$work/receipts" "$work/live"; then
    echo 'Decision: reconnect'
    exit 0
fi
echo 'Decision: keep checkout closed and restore separately'
pg_restore -U recovery --exit-on-error --no-owner --no-acl -d candidate "$work/sales.dump"
export PGDATABASE=candidate PGUSER=recovery
[ "$(sql "$snapshot")" = '1|350' ]
echo 'Rejected stale export: missing sale 2'
if [ "$2" = gap ]; then
    echo 'No replay authorization. Escalate to incident lead for recovery source.'
    exit 3
fi
# Approved replay from the payment journal, with the original request key.
tail -n 1 "$work/receipts" | psql -Xq -v ON_ERROR_STOP=1 -c "COPY sales FROM STDIN DELIMITER '|'"
sql "$snapshot" > "$work/recovered"
diff "$work/receipts" "$work/recovered"
cat "$work/recovered"
echo 'Decision: candidate reconciled, hold for routing approval'
