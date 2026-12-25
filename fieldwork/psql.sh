#!/bin/sh
set -eu
release=$1
brief=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
[ "$(psql --version | cut -d' ' -f3)" = "$release" ]
echo "Client and server $release / $brief"

# Independently render the expected client bytes with this release's own psql.
case "$brief" in
    harbour)
        report='SELECT name,balance FROM transfer ORDER BY id'
        set -- --csv
        ;;
    depot)
        report='SELECT balance,name FROM transfer ORDER BY id DESC'
        set -- -At -F '~'
        ;;
    *) exit 2 ;;
esac
answer() {
    status=0
    psql -Xq -v VERBOSITY=verbose -v help_only="$1" -v book="$book" -v sender="$sender" \
        -v recipient="$recipient" -v amount="$2" -f /answer.sql > "$work/out" 2> "$work/err" || status=$?
    echo "help_only=$1 amount=$2 exit=$status (expected $3)"
    cat "$work/err" >&2
    [ "$status" = "$3" ] || exit 1
    if [ "$status" = 3 ]; then
        grep -Eq '23514: .*"credit_limit"' "$work/err" || exit 1
    else
        [ ! -s "$work/err" ] || exit 1
    fi
    if ! cmp "$work/expected" "$work/out"; then
        echo 'Unexpected stdout. Expected then received:' >&2
        cat "$work/expected" "$work/out" >&2
        exit 1
    fi
    # A fresh client sees only committed rows. Include the bystander and both keys.
    sql "TABLE $quoted ORDER BY id" > "$work/rows"
    cat "$work/rows"
    cmp "$work/balances" "$work/rows" || {
        echo 'Unexpected durable balances' >&2
        exit 1
    }
}
# Record top-level transactions even when the script uses savepoints.
psql -Xq -v ON_ERROR_STOP=1 -f - << 'SQL'
CREATE TABLE writes (tx text);
CREATE FUNCTION record_write() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO writes VALUES (pg_current_xact_id()::text);
    RETURN NULL;
END;
$$;
SQL
for fixture in first changed; do
    case "$fixture" in
        first)
            book='Dock A'
            sender="O'Neil, Sam"
            recipient='East'
            amount=4
            debit=1
            credit=2
            ;;
        changed)
            book='West "B"'
            sender='Bay "3"'
            recipient="D'Arcy, Jr"
            amount=9
            debit=8
            credit=5
            ;;
    esac
    quoted=$(
        psql -XAtq -v ON_ERROR_STOP=1 -v book="$book" -f - << 'SQL'
SELECT format('%I', :'book');
SQL
    )
    psql -Xq -v ON_ERROR_STOP=1 -v debit="$debit" -v credit="$credit" -v book="$book" -v sender="$sender" -v recipient="$recipient" -f - << 'SQL'
CREATE TABLE :"book" (id int PRIMARY KEY, name text UNIQUE NOT NULL,
    balance int NOT NULL CHECK (balance >= 0), CONSTRAINT credit_limit CHECK (id <> :credit OR balance <= 30));
INSERT INTO :"book" VALUES (3,'Reserve',7),(:credit,:'recipient',10),(:debit,:'sender',100);
CREATE TRIGGER track AFTER UPDATE ON :"book" FOR EACH ROW EXECUTE FUNCTION record_write();
SQL
    echo "$fixture / $quoted before"
    sql "TABLE $quoted ORDER BY id" > "$work/balances"
    cat "$work/balances"
    transfer="WITH transfer AS (SELECT id, name, balance + CASE id
        WHEN $debit THEN -$amount WHEN $credit THEN $amount ELSE 0 END AS balance FROM $quoted)"
    sql "$transfer TABLE transfer ORDER BY id" > "$work/after"
    psql -Xq -v ON_ERROR_STOP=1 "$@" -c "$transfer $report" > "$work/report"
    psql -Xq -c '\h UPDATE' > "$work/expected"
    answer true "$amount" 0
    : > "$work/expected"
    answer false 25 3
    mv "$work/after" "$work/balances"
    mv "$work/report" "$work/expected"
    answer false "$amount" 0
    cat "$work/out"
    # Credit-first autocommit can leave no damage on failure but split the successful writes.
    [ "$(sql "SELECT count(DISTINCT tx) FROM writes")" = 1 ] || {
        echo 'Transfer rows were committed separately' >&2
        exit 1
    }
    sql "DROP TABLE $quoted; TRUNCATE writes"
done
echo "Verified $release $brief psql script."
