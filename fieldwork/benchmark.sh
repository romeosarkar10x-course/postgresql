#!/bin/sh
# Run as postgres in the fieldwork container. All measurements use a private cluster.
set -eu
export LC_ALL=C
work=$(mktemp -d)
export PGHOST="$work" PGDATABASE=postgres PGUSER=postgres
cluster="$work/cluster"
trap 'pg_ctl -D "$cluster" -m immediate -w stop >/dev/null 2>&1 || true' EXIT
initdb -D "$cluster" -A trust --no-locale > /dev/null
cat >> "$cluster/postgresql.conf" << CONFIG
listen_addresses = ''
unix_socket_directories = '$work'
CONFIG
pg_ctl -D "$cluster" -l "$work/server.log" -w start > /dev/null
compare_workloads() {
    size=$1
    lookup="SELECT id,placed_at FROM orders WHERE merchant_id=2 AND status='paid' ORDER BY placed_at DESC,id DESC LIMIT 5"
    report="SELECT merchant_id,sum(total) FROM orders WHERE status='paid' GROUP BY merchant_id ORDER BY merchant_id"
    for phase in baseline indexed; do
        if [ "$phase" = indexed ]; then
            psql -Xq -v ON_ERROR_STOP=1 -c "CREATE INDEX candidate ON orders(merchant_id,placed_at DESC,id DESC) WHERE status='paid'"
        fi
        echo "$size $phase"
        psql -XAt -v ON_ERROR_STOP=1 -c "$lookup" -c "$report" > "$work/$phase"
        if [ "$phase" = indexed ]; then
            cmp "$work/baseline" "$work/indexed"
            psql -X -c "SELECT pg_relation_size('candidate') AS index_bytes"
        fi
        psql -X -v ON_ERROR_STOP=1 -c "EXPLAIN (ANALYZE,BUFFERS) $lookup" -c "EXPLAIN (ANALYZE,BUFFERS) $report" \
            -c "BEGIN; EXPLAIN (ANALYZE,BUFFERS,WAL) UPDATE orders SET placed_at=placed_at+interval '1 minute' WHERE id<=50; ROLLBACK;"
    done
    psql -Xq -v ON_ERROR_STOP=1 -c 'DROP INDEX candidate'
}
echo 'Predict the effect of a partial index on a five-row lookup, an all-stall sum and 50 writes.'
psql -Xq -v ON_ERROR_STOP=1 -f /fixtures/seed.sql
compare_workloads small
psql -Xq -v ON_ERROR_STOP=1 -f /fixtures/scale.sql
compare_workloads skewed

cat > "$work/lookup.sql" << 'SQL'
SELECT id, placed_at
FROM orders
WHERE merchant_id = :merchant AND status = 'paid'
ORDER BY placed_at DESC, id DESC
LIMIT 5;
SQL

echo 'Gate lookup benchmark. Each case uses one local client and one prepared SELECT.'
echo 'The first 10 transactions warm the cache and the connection. The next 100 supply the client latency samples.'
psql -X -c "SELECT merchant_id, count(*) AS eligible_orders FROM orders WHERE merchant_id IN (1,2) AND status='paid' GROUP BY merchant_id ORDER BY merchant_id"

measure() {
    phase=$1
    merchant=$2
    prefix="$work/lookup-$phase-$merchant"
    pgbench -n -c 1 -j 1 -t 110 -M prepared -f "$work/lookup.sql" \
        -D "merchant=$merchant" -l --log-prefix="$prefix" > /dev/null
    # pgbench logs a transaction's elapsed time in microseconds in column three.
    awk 'NF < 3 || $3 !~ /^[0-9]+$/ { exit 1 }
         NR > 10 { print $3 }
         END { if (NR != 110) exit 1 }' "$prefix".* > "$work/samples"
    sort -n "$work/samples" > "$work/ranked"
    awk -v phase="$phase" -v merchant="$merchant" '
        NR == 50 { lo = $1 }
        NR == 51 { hi = $1 }
        NR == 95 { tail = $1 }
        END {
            if (NR != 100) exit 1
            printf "%-12s merchant=%d  samples=%d  median=%.3f ms  p95=%.3f ms\n",
                   phase, merchant, NR, (lo + hi) / 2000, tail / 1000
        }' "$work/ranked"
}

measure baseline 1
measure baseline 2
psql -Xq -v ON_ERROR_STOP=1 -c "CREATE INDEX gate_paid ON orders (merchant_id, placed_at DESC, id DESC) WHERE status='paid'"
measure indexed 1
measure indexed 2
echo 'Observed post-index plan for the quieter merchant'
psql -X -v ON_ERROR_STOP=1 -c "EXPLAIN (ANALYZE, BUFFERS) SELECT id, placed_at FROM orders WHERE merchant_id=2 AND status='paid' ORDER BY placed_at DESC, id DESC LIMIT 5"
echo 'Compare each merchant with itself within this run. Which change in the plan could explain its latency?'
