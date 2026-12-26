#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
read -r hash url < fieldwork/gss.sha256
echo damaged > "$scratch/${url##*/}"
if GSS_PACKAGES=$scratch ./fieldwork/run.sh gss 17.12 harbour > "$log" 2>&1; then exit 1; fi
grep -Fq FAILED "$log"
for release in 17.12 18.7; do
    for fixture in harbour depot; do
        case "$fixture" in
            harbour) allowed=pilot denied=driver role=dispatcher ;;
            depot) allowed=driver denied=pilot role=receiver ;;
        esac
        status=0
        ./fieldwork/run.sh gss "$release" "$fixture" > "$log" 2>&1 || status=$?
        cat "$log"
        name=$(sed -n 's/^Fieldwork container //p' "$log")
        [ -n "$name" ]
        remaining=$(docker ps -aq --filter "name=^/$name$")
        [ -z "$remaining" ]
        [ "$status" = 0 ]
        for phase in Online Cached; do
            grep -Fxq "$phase $role|$allowed@LEDGER.TEST|t|f" "$log"
        done
        grep -Fq 'postgres/db.ledger.test@LEDGER.TEST' "$log"
        grep -Fq "no match in usermap \"crew\" for user \"$role\" authenticated as \"$denied@LEDGER.TEST\"" "$log"
        grep -Fq 'GSSAPI authentication failed' "$log"
        grep -Fq 'krbtgt/LEDGER.TEST@LEDGER.TEST' "$log"
        grep -Fq 'kvno: Cannot contact any KDC' "$log"
        grep -Fq 'kinit.mit: Cannot contact any KDC' "$log"
        grep -Fxq "Verified $release $fixture GSSAPI." "$log"
    done
done
