#!/bin/sh
set -eu
release=$1
lab_major=${release%.*}
export PATH=/opt/course/bin:/usr/bin:/bin LD_LIBRARY_PATH=/opt/course/lib
. /fieldwork/cluster.sh
[ "$(sql 'SHOW server_version')" = "$release-course" ]
[ "$(sql 'SHOW debug_assertions')" = on ]
cd "$work"
"$(pg_config --pkglibdir)/pgxs/src/test/regress/pg_regress" \
    --bindir=/opt/course/bin --inputdir=/fieldwork/pgxs parcels || {
    cat regression.diffs >&2
    exit 1
}
cat results/parcels.out
echo "Verified $release parcels."
