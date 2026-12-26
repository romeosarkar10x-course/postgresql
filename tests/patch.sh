#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
log=$scratch/log
read -r hash file < fieldwork/patch.sha256
echo damaged > "$scratch/$file"
if PATCH_PACKAGES=$scratch ./fieldwork/run.sh patch 17.12 accept > "$log" 2>&1; then exit 1; fi
grep -Fq "$file: FAILED" "$log"
run() {
    status=0
    ./fieldwork/run.sh patch "$1" "$2" > "$log" 2>&1 || status=$?
    cat "$log"
    name=$(sed -n 's/^Fieldwork container //p' "$log")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ] || exit 1
    [ "$status" = "$3" ] || exit 1
    if [ "$3" = 124 ]; then return; fi
    grep -Fxq 'backup successfully verified' "$log"
    grep -Fxq 'monitor=parent virtual=42601' "$log"
    if [ "$1" = 17.12 ]; then
        before=170011
        after=170012
        grep -Fxq 'directory=restored version=170012' "$log"
        grep -Fxq 'read=170012 restrict=23503 generated=stored,expression' "$log"
    else
        before=170012
        after=180007
        grep -Fxq 'directory=upgraded version=180007' "$log"
        grep -Fxq 'monitor=path obsolete=42703' "$log"
        grep -Fxq 'read=180007 restrict=23001 generated=stored,expression,virtual' "$log"
        grep -Fq 'plan 180007 Index Scan' "$log"
    fi
    grep -Fxq "directory=restored version=$before" "$log"
    grep -Fq "plan $before Nested Loop" "$log"
    grep -Fxq "fresh=$after policy=$2 units=10" "$log"
    if [ "$2" = deny ]; then
        grep -Fxq 'Promotion blocked 42501' "$log"
        grep -Fxq "fresh=$before policy=fallback units=9" "$log"
    fi
    grep -Fxq "Verified target=$1 policy=$2" "$log"
}
DRILL_TIMEOUT=1 run 17.12 accept 124
for target in 17.12 18.7; do
    run "$target" accept 0
    run "$target" deny 0
done
