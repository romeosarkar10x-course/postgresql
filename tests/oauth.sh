#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
sh fieldwork/build-pgxs.sh "$@"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
for invalid in '17.12 harbour' '18.7 external'; do
    status=0
    ./fieldwork/run.sh oauth $invalid > "$log" 2>&1 || status=$?
    [ "$status" = 2 ]
    if grep -q 'Fieldwork container' "$log"; then exit 1; fi
done
for fixture in harbour depot; do
    case "$fixture" in
        harbour) role=courier subject=pilot scope=dispatch ;;
        depot) role=receiver subject=driver scope=unload ;;
    esac
    status=0
    ./fieldwork/run.sh oauth 18.7 "$fixture" > "$log" 2>&1 || status=$?
    cat "$log"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ]
    remaining=$(docker ps -aq --filter "name=^/$name$")
    [ -z "$remaining" ]
    [ "$status" = 0 ]
    if grep -Eq '[a-f0-9]{64}' "$log"; then exit 1; fi
    sed -n '/^Issuer rejected/,$p' "$log" > "$scratch/actual"
    diff -u - "$scratch/actual" << EOF_TRACE
Issuer rejected invalid client
Issued $subject postgres $scope
Connected $role|oauth:$subject
Issued $subject reports $scope
Rejected registry denied wrong audience
Issued $subject postgres audit
Rejected registry denied wrong scope
Issued $subject postgres $scope
Connected $role|oauth:$subject
Issuer offline ECONNREFUSED
Connected $role|oauth:$subject
Rejected registry unavailable
Connected $role|oauth:$subject
Verified 18.7 $fixture OAuth.
EOF_TRACE
done
