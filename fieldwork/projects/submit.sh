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
result=failed
if sh fieldwork/single.sh project "$2" "$1" "$3"; then
    result=passed
fi
printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%FT%TZ)" "$1" "$3" "$4" "$result" >> project-attempts.tsv
echo "$1 $3 $4 automatic checks: $result"
[ "$result" = passed ]
