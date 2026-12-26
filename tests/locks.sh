#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-locks.sql << 'SQL'$/,/^SQL$/p" fieldwork/locks.md | sed '1d;$d' > "$scratch/example"
cat > "$scratch/alternative" << 'SQL'
CREATE VIEW waits AS
SELECT w.application_name AS waiter,h.application_name AS blocker
FROM pg_stat_activity w CROSS JOIN LATERAL unnest(pg_blocking_pids(w.pid)) AS p(pid)
JOIN pg_stat_activity h ON h.pid=p.pid
WHERE w.application_name IN ('A','B','C') AND h.application_name IN ('A','B','C');
CREATE VIEW recovery AS
SELECT d.* FROM decisions d WHERE EXISTS(
    SELECT FROM pg_prepared_xacts p WHERE p.gid=d.gid AND p.database=current_database());
SQL
sed "s/WHERE w.application_name/WHERE w.application_name <> 'C' AND w.application_name/" "$scratch/example" > "$scratch/missing"
sed "s/WHERE w.application_name/WHERE w.application_name <> 'A' AND w.application_name/" "$scratch/example" > "$scratch/cycle"
sed "s/gid, decision FROM pg_prepared_xacts JOIN/gid, coalesce(decision,'rollback') AS decision FROM pg_prepared_xacts LEFT JOIN/" "$scratch/example" > "$scratch/guess"
sed '/^SELECT gid/,$d' "$scratch/example" > "$scratch/stale"
echo 'SELECT * FROM decisions;' >> "$scratch/stale"
sed "s/gid, decision FROM/gid, 'commit'::text AS decision FROM/" "$scratch/example" > "$scratch/commit"
sed "s/WHERE database=current_database();/;/" "$scratch/example" > "$scratch/global"
run() {
    status=0
    ./fieldwork/run.sh locks "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    for line in 'edges B>A,C>B' 'cancel t' 'B 25P02' 'edges -' 'edges A>B,B>A' 'cycle A>B,B>A' \
        "pending $1-3" 'held 1,2' 'pending -' 'released 3' 'annex remote|commit' 'receipt 42' 'unresolved 0' "Verified $release $1 locks."; do
        grep -Fxq "$line" "$scratch/log"
    done
    [ "$(grep -Exc '[AB] 40P01' "$scratch/log")" = 1 ]
    [ "$(grep -Fxc 'B 55P03' "$scratch/log")" = 3 ]
    [ "$(grep -Fxc 'B 57014' "$scratch/log")" = 2 ]
    [ "$(grep -Fxc 'actions -' "$scratch/log")" = 2 ]
}
for release in 17.12 18.7; do
    run harbour example 0 'final 1=18,2=8,3=20'
    run depot example 0 'final 1=38,2=48,3=40'
    run depot alternative 0 'final 1=38,2=48,3=40'
    run harbour missing 1 'Expected edges B>A,C>B'
    run depot cycle 1 'Expected edges A>B,B>A'
    run harbour guess 1 'actions harbour-1=commit,harbour-2=rollback,harbour-3=rollback'
    run depot stale 1 'actions depot-1=rollback,depot-2=commit,old=commit,remote=commit'
    run harbour global 1 'actions harbour-1=commit,harbour-2=rollback,remote=commit'
    run depot commit 1 'actions depot-1=commit,depot-2=commit'
done
