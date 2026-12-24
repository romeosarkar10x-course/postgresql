#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
usage() {
    echo 'Usage from repository root: ./fieldwork/projects/submit.sh bank|tickets|analytics|tenants|events|incident answer.sql first|retest independent|assisted' >&2
    exit 2
}
[ "$#" = 4 ] || usage
case "$1" in bank | tickets | analytics | tenants | events | incident) ;; *) usage ;; esac
case "$3" in first | retest) ;; *) usage ;; esac
case "$4" in independent | assisted) ;; *) usage ;; esac
[ -f "$2" ] || usage
file=$(realpath "$2")
result=failed
if docker run --rm --user postgres --network none --memory 512m --cpus 2 \
    -v "$PWD/fieldwork:/fieldwork:ro" -v "$file:/answer.sql:ro" postgres:17 \
    timeout 90 sh /fieldwork/projects/assess.sh "$1" "$3"; then
    result=passed
fi
printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$1" "$3" "$4" "$result" >> project-attempts.tsv
echo "$1 $3 $4 automatic checks: $result"
[ "$result" = passed ]
