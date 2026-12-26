#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
sed -n "/^cat > harbour-load.sql << 'SQL'$/,/^SQL$/p" fieldwork/load.md | sed '1d;$d' > "$scratch/example"
sed 's/count(\*) FILTER (WHERE us IS NULL)/count(*)-count(us)/;s/rate>=.9\*peak/rate*10>=9*peak/' "$scratch/example" > "$scratch/alternative"
sed 's/percentile_disc/percentile_cont/g' "$scratch/example" > "$scratch/interpolate"
sed 's/sum(retries)/count(*) FILTER (WHERE retries>0)/' "$scratch/example" > "$scratch/retried"
sed 's/count(us)/count(*)/' "$scratch/example" > "$scratch/errors"
sed 's/rate>=.9/rate>.9/' "$scratch/example" > "$scratch/boundary"
run() {
    status=0
    ./fieldwork/run.sh load "$release" "$1" "$scratch/$2" > "$scratch/log" 2>&1 || status=$?
    echo "$release $1 $2 exit $status"
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/log")
    remaining=$(docker ps -aq --filter "name=^/$name$")
    if [ -z "$name" ] || [ -n "$remaining" ] || [ "$status" != "$3" ] || ! grep -Fxq "$4" "$scratch/log"; then
        cat "$scratch/log"
        exit 1
    fi
    [ "$status" = 0 ] || return 0
    case "$1" in harbour) hot=1600000 ;; depot) hot=1200000 ;; esac
    grep -Fxq "orders|hot|merchants 2000000|$hot|101" "$scratch/log"
    awk -F'|' '
        /^(read|write|mixed)[|]/ {
            if ($2 !~ /^(cold|warm)$/ || $3 !~ /^(5|10|25|50|100|200)$/) exit 1
            if (NF==3) {
                if (++point[$1,$2]!=1) exit 1
                points++
            } else {
                if (NF!=11 || $4 !~ /^[12]$/ || ++seen[$1,$2,$3,$4]!=1 || $5+0<=0 ||
                    $6!=32*$3 || $7!=0 || $8!=0 || $9+0<=0 || $9+0>$10+0 || $10+0>$11+0) exit 1
                runs++
            }
        }
        END {if (runs!=72 || points!=6) exit 1}' "$scratch/log"
}
for release in 17.12 18.7; do
    run harbour example 0 "Verified $release harbour load."
    run depot alternative 0 "Verified $release depot load."
    for error in interpolate retried errors; do
        run harbour "$error" 1 'Expected counts and nearest-rank latency in microseconds for every run.'
    done
    run depot boundary 1 'Expected first client count reaching 90% of peak mean TPS per workload and cache.'
done
