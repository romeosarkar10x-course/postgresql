#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-isolation.sql << 'SQL'$/,/^SQL$/p" fieldwork/isolation.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE FUNCTION withdraw(int,int,int) RETURNS boolean LANGUAGE sql AS $$
    WITH paid AS (
        UPDATE tills SET balance=balance-$2
        WHERE id=$1 AND balance >= $2 AND $2+$3 <= (SELECT sum(balance) FROM tills)
        RETURNING id
    ) SELECT EXISTS(SELECT FROM paid)
$$;
SQL
sed 's/ AND (SELECT sum.*;/;/' "$scratch/example" > "$scratch/local"
sed 's/>= \$3/> \$3/' "$scratch/example" > "$scratch/strict"
sed 's/RETURN FOUND/RETURN true/' "$scratch/example" > "$scratch/reply"
sed 's/balance=balance-\$2/balance=balance-1/' "$scratch/example" > "$scratch/amount"
sed 's/balance >= \$2 AND //' "$scratch/example" > "$scratch/overdraw"
run() {
    status=0
    ./fieldwork/run.sh isolation "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    if [ -z "$name" ] || [ -n "$(docker ps -aq --filter "name=^/$name$")" ] || [ "$status" != "$3" ] || ! grep -Fq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    [ "$(grep -Fxc 'SIReadLock desk_a,desk_b' "$scratch/log")" = 2 ]
    [ "$(grep -Fxc 'B 40001' "$scratch/log")" = 2 ]
    grep -Fxq "Verified $release $1 isolation." "$scratch/log"
    if [ "$1" = harbour ]; then
        for line in 'read uncommitted reads 100 101' 'read committed reads 100 101' \
            'repeatable read reads 100 100' 'serializable reads 100 100' \
            'stale 1=85,2=80|165' 'relative 1=75,2=80|155' 'skew 1=40,2=20|60' \
            'retried decline 1=40,2=80|120' 'retried approve 1=40,2=20|60'; do
            grep -Fxq "$line" "$scratch/log"
        done
    else
        grep -Fxq 'retried decline 1=70,2=120|190' "$scratch/log"
        grep -Fxq 'retried approve 1=70,2=45|115' "$scratch/log"
    fi
}
for release in 17.12 18.7; do
    run harbour example 0 Verified
    run depot example 0 Verified
    run depot alternative 0 Verified
    run harbour local 1 'Expected B 00000 f'
    run depot strict 1 'Expected B 00000 t'
    run harbour reply 1 'Expected B 00000 f'
    run depot amount 1 'skew 1=144,2=119|263'
    run harbour overdraw 1 'B 23514'
done
