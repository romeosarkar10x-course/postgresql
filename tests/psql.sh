#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-psql.sql << 'SQL'$/,/^SQL$/p" fieldwork/operations.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/practice" << 'SQL'
\set ON_ERROR_STOP 1
\if :help_only
\h UPDATE
\else
BEGIN;
UPDATE :"book" SET balance = balance - :'amount'::int WHERE name = :'sender';
UPDATE :"book" SET balance = balance + :'amount'::int WHERE name = :'recipient';
COMMIT;
\pset format unaligned
\pset tuples_only on
\pset fieldsep '~'
SELECT balance, name FROM :"book" ORDER BY id DESC;
\endif
SQL
sed -e 's/^BEGIN;/START TRANSACTION;/' -e 's/^COMMIT;/END;/' -e 's/ORDER BY id DESC/ORDER BY -id/' "$scratch/practice" > "$scratch/alternative"
sed '/^BEGIN;/d; /^COMMIT;/d' "$scratch/practice" > "$scratch/autocommit"
sed '/ON_ERROR_STOP/d' "$scratch/practice" > "$scratch/continue"
sed 's/tuples_only on/tuples_only off/' "$scratch/practice" > "$scratch/header"
sed 's/h UPDATE/h INSERT/' "$scratch/practice" > "$scratch/help"
sed 's/:"book"/"Dock A"/g' "$scratch/practice" > "$scratch/fixed"
sed "s/name = :'sender'/id = 1/; s/name = :'recipient'/id = 2/" "$scratch/practice" > "$scratch/ids"
sed -n '/^BEGIN;/d; /^COMMIT;/d; /WHERE name = .*sender/{ h; d; }; /WHERE name = .*recipient/G; p' "$scratch/practice" > "$scratch/split"
run() {
    status=0
    ./fieldwork/run.sh psql "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    cat "$scratch/log"
    [ "$status" = "$3" ]
    grep -Fq "$4" "$scratch/log"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    if [ "$status" = 0 ]; then
        [ "$(grep -c 'amount=25 exit=3' "$scratch/log")" = 2 ]
        grep -Fq "Verified $release $1 psql script." "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 '"O'\''Neil, Sam",96'
    run depot autocommit 1 'Unexpected durable balances'
    run depot continue 1 'exit=0 (expected 3)'
    run depot header 1 'Unexpected stdout'
    run depot help 1 'Unexpected stdout'
    run depot fixed 1 '42P01'
    run depot ids 1 'exit=0 (expected 3)'
    run depot split 1 'Transfer rows were committed separately'
    run depot alternative 0 "19~D'Arcy, Jr"
    run depot practice 0 '91~Bay "3"'
done
