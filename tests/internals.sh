#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
sh fieldwork/build-pgxs.sh "$@"
log=$(mktemp)
trap 'rm -f "$log"' EXIT
# Even an inherited connection target must never replace the temporary cluster.
export INTERNALS_CLEAN=yes PGHOST=/no/such/socket PGDATABASE=missing PGUSER=missing PGOPTIONS=-cno_such_setting=1
for release in 17.12 18.7; do
    for mode in interrupt timeout; do
        : > "$log"
        DRILL_TIMEOUT=4 ./fieldwork/run.sh internals "$release" > "$log" 2>&1 &
        runner=$!
        while ! grep -q '^Private backend ' "$log"; do
            kill -0 "$runner" || {
                cat "$log"
                exit 1
            }
            sleep 0.01
        done
        read -r worker scratch << EOF2
$(awk '/^Private backend / {print $3, $4}' "$log")
EOF2
        server=$(head -1 "$scratch/data/postmaster.pid")
        if [ "$mode" = interrupt ]; then
            kill -TERM "$runner"
            expected=130
        else
            # GNU timeout resumes its process group when it sends TERM.
            kill -STOP "$worker"
            expected=124
        fi
        status=0
        wait "$runner" || status=$?
        cat "$log"
        [ "$status" = "$expected" ]
        [ ! -e "$scratch" ]
        if kill -0 "$worker" 2> /dev/null || kill -0 "$server" 2> /dev/null; then
            echo "Process survived $mode" >&2
            exit 1
        fi
    done
    for run in 1 2; do
        ./fieldwork/run.sh internals "$release" > "$log" 2>&1 || {
            cat "$log"
            exit 1
        }
        cat "$log"
        scratch=$(awk '/^Private backend / {print $4}' "$log")
        [ -n "$scratch" ]
        [ ! -e "$scratch" ]
        grep -Fxq "Verified $release internals." "$log"
    done
done
