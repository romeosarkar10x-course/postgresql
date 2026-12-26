#!/bin/sh
set -eu
[ "$#" = 3 ] || exit 2
case "$1" in 17.12 | 18.7) ;; *) exit 2 ;; esac
case "$2" in desk | depot) ;; *) exit 2 ;; esac
exec 3< "$3"
cd "$(dirname "$0")/.."
prefix=$PWD/.debug/$1/opt/course
limit=${DRILL_TIMEOUT:-90}
case "$limit" in [1-9] | [1-8][0-9] | 90) ;; *) exit 2 ;; esac
exec env -i PATH="$prefix/bin:/usr/bin:/bin" LD_LIBRARY_PATH="$prefix/lib" LC_ALL=C MALLOC_ARENA_MAX=2 \
    timeout -k 15 "$limit" prlimit --cpu=45 --as=1073741824 --fsize=67108864 --core=0 \
    sh -eu -s -- "$1" "$2" "$prefix" << 'LAB'
[ "$(postgres --version)" = "postgres (PostgreSQL) $1-course" ]
scratch=$(mktemp -d /tmp/ledger-executor.XXXXXXXX)
export HOME=$scratch TMPDIR=$scratch PGDATA=$scratch/data
trap 'rm -rf "$scratch"' EXIT
trap 'exit 130' HUP INT TERM
echo "Private executor $scratch"
head -c 1025 <&3 > "$scratch/model"
exec 3<&-
[ "$(wc -c < "$scratch/model")" -le 1024 ]
initdb --no-sync --no-locale -A trust > /dev/null
cd "$scratch"
python3 -I "$OLDPWD/fieldwork/executor.py" "$1" "$2" "$3"
LAB
