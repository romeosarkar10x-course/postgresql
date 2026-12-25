#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
# Enable two-phase commit only in this disposable reference cluster.
echo "max_prepared_transactions = 2" >> "$cluster/postgresql.conf"
pg_ctl -D "$cluster" -l "$work/log" -w restart > /dev/null
verify_copy
case "$site" in
    harbour) shipment=5 ;;
    depot) shipment=8 ;;
esac
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ] || exit 1
export PGOPTIONS='-c statement_timeout=3s'

# Compare complete CSV records, including the difference between NULL and empty text.
compare_rows() {
    printf '%s\n' "$2" > "$work/expected"
    if ! cmp -s "$work/expected" "$work/actual"; then
        echo "$1 expected" >&2
        cat "$work/expected" >&2
        echo 'Received' >&2
        cat "$work/actual" >&2
        exit 1
    fi
    echo "$1"
    cat "$work/actual"
}
expect() {
    psql -Xqt --csv -P null=NULL -v ON_ERROR_STOP=1 -c "$2" > "$work/actual"
    compare_rows "$1" "$3"
    succeeded=yes
}
reject() {
    status=0
    psql -Xqt -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$3" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -Eq "^ERROR:  $2:" "$work/error"; then
        echo "$1 expected SQLSTATE $2 for $3" >&2
        cat "$work/error" >&2
        exit 1
    fi
    echo "$1 rejected $2"
    rejected=yes
}
# Each foreign case gets its own committed source row and server. The second
# connection uses the same private socket and database as the first.
sql 'CREATE EXTENSION postgres_fdw'
foreign_source() {
    sql "CREATE TABLE ${1}_source(units integer);
        INSERT INTO ${1}_source VALUES ($shipment);
        CREATE SERVER $1 FOREIGN DATA WRAPPER ${2:-postgres_fdw} OPTIONS (host '$work', dbname 'postgres')"
}
foreign_link() {
    sql "CREATE USER MAPPING FOR CURRENT_USER SERVER $1;
        CREATE FOREIGN TABLE ${1}_link(units integer) SERVER $1 OPTIONS (table_name '${1}_source')"
}

for fixture in /fieldwork/reference/*.case; do
    command_id=$(basename "$fixture" .case)
    succeeded=no rejected=no
    . "$fixture"
    [ "$succeeded" = yes ] && [ "$rejected" = yes ] || exit 1
    echo "Checked $command_id"
done
expect "no prepared transactions remain" "SELECT count(*) FROM pg_prepared_xacts" "0"
echo "Verified $release $site reference."
