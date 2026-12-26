#!/bin/sh
set -eu
release=$1
site=$2
lab_major=${release%%.*}
. /fieldwork/cluster.sh
export PGOPTIONS='-c statement_timeout=3s -c DateStyle=ISO,MDY'
cd /fieldwork/portability
[ "$(sql "SELECT split_part(current_setting('server_version'),' ',1)")" = "$release" ]
echo "PostgreSQL $release" >&2
reject() {
    status=0
    psql -XAtq -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -c "$(cat "$1.case")" > "$work/error" 2>&1 || status=$?
    if [ "$status" != 1 ] || ! grep -Eq "^ERROR:  $2:" "$work/error"; then
        cat "$work/error" >&2
        exit 1
    fi
    echo "PostgreSQL $1 $2" >&2
}
reject keyword 42601
reject limit 42701
[ "$(sql "$(cat syntax.case)")" = 1 ]
[ "$(sql "$(cat behavior.case)")" = 2026-01-02 ]
echo 'PostgreSQL syntax 1' >&2
echo 'PostgreSQL behavior 2026-01-02' >&2
sql "$(cat setup.case)"
if [ "$site" = depot ]; then sql "$(cat depot.case)"; fi
sql "$(cat report.case)"
echo retest
sql "$(cat retest.case)"
sql "$(cat report.case)"
