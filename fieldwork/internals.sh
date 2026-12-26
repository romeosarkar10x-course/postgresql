#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
[ "$#" = 1 ] || exit 2
case "$1" in 17.12 | 18.7) ;; *) exit 2 ;; esac
prefix=$PWD/.debug/$1/opt/course
[ -x "$prefix/bin/postgres" ] || {
    echo 'First run sh fieldwork/build-pgxs.sh ARCHIVE_DIRECTORY' >&2
    exit 2
}
limit=${DRILL_TIMEOUT:-90}
case "$limit" in
    [1-9] | [1-8][0-9] | 90) ;;
    *) exit 2 ;;
esac
# Run only this fixed script with the staged libpq and no inherited connection settings.
exec env -i PATH="$prefix/bin:/usr/bin:/bin" LD_LIBRARY_PATH="$prefix/lib" LC_ALL=C MALLOC_ARENA_MAX=2 \
    timeout -k 15 "$limit" prlimit --cpu=45 --as=1073741824 --fsize=67108864 --core=0 \
    sh -eu -s -- "$1" "$prefix" << 'LAB'
prefix=$2
[ "$(postgres --version)" = "postgres (PostgreSQL) $1-course" ]
header=$prefix/include/postgresql/server/catalog/pg_operator.h
grep -F 'CATALOG(pg_operator,2617,' "$header"
grep -E 'oprrest .*BKI_LOOKUP_OPT\(pg_proc\)' "$header"
bki=$prefix/share/postgresql/postgres.bki
grep '^create pg_operator 2617$' "$bki"
grep "^insert ( 96 '=' .* 23 23 16 .* 65 101 105 )" "$bki"
grep '^insert ( 101 eqsel ' "$bki"

scratch=$(mktemp -d /tmp/ledger-internals.XXXXXXXX)
export HOME=$scratch TMPDIR=$scratch PGHOST=$scratch PGDATA=$scratch/data PGDATABASE=postgres PGUSER=dispatcher
cleanup() {
    trap '' HUP INT TERM
    if [ -f "$PGDATA/postmaster.pid" ]; then pg_ctl -t 10 -m immediate -w stop; fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
initdb --no-sync --no-locale -A trust -U "$PGUSER" > /dev/null
cat >> "$PGDATA/postgresql.conf" <<CONF
unix_socket_directories = '$scratch'
listen_addresses = ''
shared_buffers = '32MB'
max_connections = 12
temp_file_limit = '16MB'
max_wal_size = '64MB'
min_wal_size = '32MB'
CONF
pg_ctl -l "$scratch/server.log" -w start || {
    cat "$scratch/server.log"
    exit 1
}
sql() {
    psql -XAtq -v ON_ERROR_STOP=1 "$@"
}
[ "$(sql -c 'SHOW data_directory')" = "$PGDATA" ]
[ "$(sql -c 'SHOW unix_socket_directories')" = "$scratch" ]
[ -z "$(sql -c 'SHOW listen_addresses')" ]
echo "Private backend $$ $scratch"
operator=$(sql -c "SELECT tableoid,oid,oprcode,oprrest::oid,oprrest FROM pg_operator WHERE oid='=(integer,integer)'::regoperator")
echo "$operator"
[ "$operator" = '2617|96|int4eq|101|eqsel' ]
[ "$(sql -c 'SHOW debug_assertions')" = on ]
sql <<'SQL'
CREATE TABLE dispatch(lane integer);
INSERT INTO dispatch SELECT CASE WHEN i<=700 THEN 1 WHEN i<=900 THEN 2 END FROM generate_series(1,1000) i;
ANALYZE dispatch;
SELECT null_frac, n_distinct, most_common_vals, most_common_freqs FROM pg_stats WHERE tablename='dispatch';
SQL
for pair in 1:700 2:200; do
    query="SELECT * FROM dispatch WHERE lane=${pair%:*}"
    plan=$(sql -c "EXPLAIN (ANALYZE, TIMING OFF) $query")
    echo "$plan"
    grep -Eq "^Seq Scan on dispatch .*rows=${pair#*:} .*actual rows=${pair#*:}(\.0+)? loops=1" <<EOF2
$plan
EOF2
done
system=$(sql -c 'SELECT system_identifier FROM pg_control_system()')
heap=$(sql -c "SELECT pg_relation_filepath('dispatch')")
pg_basebackup -D "$scratch/copy" -X stream --manifest-checksums=SHA256 --no-sync --checkpoint=fast
pg_ctl -w stop
python3 -I fieldwork/manifest.py "$scratch/copy" "$system" "$heap"

echo 'EXPLAIN SELECT * FROM dispatch WHERE lane=1;' > "$scratch/query"
gdb -nx -batch -iex 'maintenance set worker-threads 2' -iex 'set auto-load off' -iex 'set debuginfod enabled off' \
    -ex 'set disable-randomization off' -ex 'break var_eq_const if oproid == 96 && constval == 1' \
    -ex "run --single -D $PGDATA postgres < $scratch/query" \
    -ex 'bt 12' -ex 'finish' -ex 'continue' "$prefix/bin/postgres" > "$scratch/trace" 2>&1 || {
        cat "$scratch/trace"
        exit 1
    }
cat "$scratch/trace"
grep -Fq 'functionId=101' "$scratch/trace"
grep -Fq 'oproid=96' "$scratch/trace"
grep -Eq '#[0-9]+ +.*eqsel ' "$scratch/trace"
grep -Eq 'Value returned is .* = 0\.(69999|70000|7$)' "$scratch/trace"
grep -q 'exited normally' "$scratch/trace"
echo "Verified $1 internals."
LAB
