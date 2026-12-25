#!/bin/sh
# Internal worker under run.sh's deadline. Remaining arguments are the Compose invocation.
set -eu
task=$1
shift
if [ "$task" = physical ]; then
    "$@" up -d --wait source client
    "$@" exec -T source sh -ec '
        echo "host replication postgres samenet scram-sha-256" >> "$PGDATA/pg_hba.conf"
        pg_ctl -D "$PGDATA" reload'
    "$@" up -d --wait destination
    "$@" exec -T client bash /fieldwork/physical.sh drain
    "$@" stop source
    [ "$("$@" ps --status exited --services source)" = source ]
    "$@" exec -T client bash /fieldwork/physical.sh promote
else
    "$@" up -d --wait
    "$@" exec -T client bash "/fieldwork/$task.sh"
fi
