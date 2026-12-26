#!/bin/sh
# Run from the repository root. Accept task inputs only, never Docker flags.
set -eu
image=$(sh manual/postgres-image.sh 17.12)
. fieldwork/offline.sh
volume=/var/lib/postgresql/data
shell=sh
script=$1
shift
case "$script" in
    availability | connections | corruption | monitoring | operations | contention | backfill | rescue | benchmark | recovery)
        set --
        ;;
    rollout)
        [ "$#" -le 2 ] || exit 2
        release=${1-17.12}
        image=$(sh manual/postgres-image.sh "$release")
        if [ "$release" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "${2-normal}" in normal | wrong-unit) ;; *) exit 2 ;; esac
        set -- "$release" "${2-normal}"
        ;;
    integrity | pitr | patroni)
        [ "$#" = 3 ] && [ -f "$3" ] || {
            events='table|truncate|update|delete|database'
            if [ "$script" = integrity ]; then events='index|heap'; fi
            if [ "$script" = patroni ]; then events='leader|minority|quorum'; fi
            echo "Usage: $script RELEASE $events FILE" >&2
            exit 2
        }
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$script/$2" in
            patroni/leader | patroni/minority | patroni/quorum | integrity/index | integrity/heap | pitr/table | pitr/truncate | pitr/update | pitr/delete | pitr/database) ;;
            *) exit 2 ;;
        esac
        answer=$3
        set -- "$1" "$2"
        ;;
    quota | slots)
        [ "$#" = 3 ] && [ -f "$3" ] || {
            case "$script" in
                quota) modes='table|temp|log|wal' ;;
                slots) modes='physical|logical' ;;
            esac
            echo "Usage: $script RELEASE $modes FILE" >&2
            exit 2
        }
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$script/$2" in
            quota/table | quota/temp | quota/log) capacity=8 ;;
            quota/wal) capacity=96 ;;
            slots/physical | slots/logical) capacity=224 ;;
            *) exit 2 ;;
        esac
        answer=$3
        set -- "$1" "$2"
        ;;
    spatial)
        [ "$#" = 3 ] || exit 2
        release=$1
        image=$(sh manual/postgres-image.sh "$release")
        if [ "$release" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in [1-9] | [1-9][0-9] | [1-9][0-9][0-9] | 1000) ;; *) exit 2 ;; esac
        case "$3" in standard | rush | compact) ;; *) exit 2 ;; esac
        ;;
    bundled | fdw | series | pgxs | modules | callbacks)
        [ "$#" = 1 ] || exit 2
        release=$1
        image=$(sh manual/postgres-image.sh "$release")
        if [ "$release" = 18.7 ]; then volume=/var/lib/postgresql; fi
        ;;
    capstone | incidents)
        control=no
        if [ "$script" = capstone ]; then [ "$#" = 3 ] && [ -f "$3" ] || exit 2; fi
        if [ "$script" = incidents ] && [ "${3:-}" = --control ] && [ "$#" = 3 ]; then
            control=yes
            set -- "$1" "$2"
        fi
        [ "$#" = 2 ] || { [ "$#" = 3 ] && [ -f "$3" ]; } || exit 2
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in '' | 0* | *[!0-9]* | ???????*) exit 2 ;; esac
        answer=${3:-/dev/null}
        set -- "$1" "$2" "$control"
        ;;
    managed)
        [ "$#" = 2 ] || exit 2
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in reconnect | loss | gap) ;; *) exit 2 ;; esac
        ;;
    oauth | gss | portability)
        if [ "$script" = oauth ]; then [ "${1:-}" = 18.7 ] || exit 2; fi
        [ "$#" = 2 ] || exit 2
        release=$1
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in harbour | depot) ;; *) exit 2 ;; esac
        ;;
    utilities)
        [ "$#" = 2 ] || exit 2
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in harbour | depot) ;; *) exit 2 ;; esac
        ecpg=$PWD/.ecpg/$1
        [ -x "$ecpg" ] || {
            echo 'First run sh fieldwork/build-ecpg.sh ARCHIVE_DIRECTORY' >&2
            exit 2
        }
        ;;
    settings | roles | orders | tables | partitions | views | types | functions | locale | schema | indexes | search | json | isolation | locks | routines | triggers | languages | processes | storage | heap | btree | wal | load | diagnose | planner | budget | libpq | service | pooling | replay | outbox | stream | cdc | fence | quorum | maintenance | incremental | reference | authentication | psql)
        [ "$#" = 3 ] && [ -f "$3" ] || {
            echo "Usage: $script RELEASE harbour|depot FILE" >&2
            exit 2
        }
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in harbour | depot) ;; *) exit 2 ;; esac
        if [ "$script" = libpq ]; then
            clients=$PWD/.libpq/$1
            [ -x "$clients/client" ] && [ -x "$clients/embedded" ] || {
                echo 'First run sh fieldwork/build-libpq.sh ARCHIVE_DIRECTORY' >&2
                exit 2
            }
        fi
        if [ "$script" = reference ]; then
            provider=$PWD/.seclabel/$1.so
            [ -f "$provider" ] || {
                echo 'First run sh fieldwork/build-seclabel.sh ARCHIVE_DIRECTORY' >&2
                exit 2
            }
        fi
        if [ "$script" = languages ]; then
            image=$(cat ".languages/$1") || {
                echo 'First run sh fieldwork/build-languages.sh ARCHIVE_DIRECTORY' >&2
                exit 2
            }
            echo "$image" | grep -Eq '^sha256:[0-9a-f]{64}$' || exit 2
        fi
        answer=$3
        set -- "$1" "$2"
        ;;
    packages)
        [ "$#" = 3 ] || exit 2
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in together | client-first | server-first) ;; *) exit 2 ;; esac
        archives=$3
        release=$1
        set -- "$1" "$2"
        ;;
    source-build)
        [ "$#" = 3 ] || exit 2
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in 8 | 16) ;; *) exit 2 ;; esac
        prefix=$(realpath -e "$3/opt/course")
        case "$prefix" in *,* | *'"'*) exit 2 ;; esac
        [ -x "$prefix/bin/postgres" ] || exit 2
        set -- "$1" "$2"
        ;;
    initialize)
        [ "$#" = 5 ] && [ -f "$5" ] || {
            echo 'Usage: initialize RELEASE LOCALE ENCODING on|off FILE' >&2
            exit 2
        }
        image=$(sh manual/postgres-image.sh "$1")
        if [ "$1" = 18.7 ]; then volume=/var/lib/postgresql; fi
        case "$2" in C | C.utf8) ;; *) exit 2 ;; esac
        case "$3" in UTF8 | LATIN1) ;; *) exit 2 ;; esac
        case "$4" in on | off) ;; *) exit 2 ;; esac
        answer=$5
        set -- "$1" "$2" "$3" "$4"
        ;;
    compare | cutover | patch)
        if [ "$script" = patch ]; then
            [ "$#" = 2 ] || exit 2
            case "$1" in 17.12 | 18.7) ;; *) exit 2 ;; esac
            release_target=$1
            case "$2" in accept | deny) ;; *) exit 2 ;; esac
        elif [ "$script" = cutover ]; then
            [ "$#" = 2 ] || exit 2
            case "$1" in offline | physical17 | physical18 | logical | upgrade) ;; *) exit 2 ;; esac
            case "$2" in replay | replace | redirect) ;; *) exit 2 ;; esac
        else
            set --
        fi
        docker image inspect "$image" "$(sh manual/postgres-image.sh 18.7)" > /dev/null
        image=$(timeout -k 3 90 docker build --platform linux/amd64 --quiet --network none - < fieldwork/compare.Dockerfile)
        volume=/var/lib/postgresql
        shell=bash
        ;;
    programs | project)
        [ -f "${1:-}" ] || exit 2
        answer=$1
        if [ "$script" = project ]; then
            script=projects/assess
            set -- "$2" "$3"
        else
            script=programs/check
            set --
        fi
        ;;
    *) exit 2 ;;
esac

name=ledger-single-$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
scratch=$(mktemp -d /tmp/ledger-single.XXXXXXXX)
disk_dir=
cleanup() {
    trap '' HUP INT TERM
    # The ID comes from this invocation alone, even if creation was interrupted.
    if [ -s "$scratch/id" ]; then
        id=$(cat "$scratch/id")
        docker rm -fv "$id" > /dev/null 2>&1 || {
            remaining=$(docker ps -aq --filter "id=$id")
            [ -z "$remaining" ] || exit 1
        }
    fi
    if [ -n "${disk_dir:-}" ]; then
        rm -f "$disk_dir/heap"
        rmdir "$disk_dir"
    fi
    rm -rf "$scratch"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if [ "$script" = load ]; then limit=${DRILL_TIMEOUT:-180}; fi
set -- "$image" timeout -k 3 "$limit" "$shell" "/fieldwork/$script.sh" "$@"
case "$script" in
    portability)
        set -- --mount "type=bind,src=$PWD/fieldwork/portability,dst=/fieldwork/portability,readonly" "$@"
        ;;
    utilities)
        set -- --mount "type=bind,src=$ecpg,dst=/fieldwork/ecpg,readonly" "$@"
        ;;
    patch)
        if [ "$release_target" = 17.12 ]; then
            read -r hash file < fieldwork/patch.sha256
            src=${PATCH_PACKAGES:-.patch}/$file
            [ -f "$src" ] || {
                echo "Missing $src. Follow fieldwork/patch.md" >&2
                exit 2
            }
            head -c 33554432 < "$src" > "$scratch/$file"
            (cd "$scratch" && sha256sum -c -) < fieldwork/patch.sha256
            chmod 644 "$scratch/$file"
            set -- --mount "type=bind,src=$scratch/$file,dst=/previous.deb,readonly" --tmpfs /previous:size=192m,mode=0700,uid=999,gid=999,nosuid,nodev,exec "$@"
        fi
        ;;
    spatial | series | gss)
        packages=${SPATIAL_PACKAGES:-.spatial}
        if [ "$script" = series ]; then packages=${SERIES_PACKAGES:-.series}; fi
        if [ "$script" = gss ]; then packages=${GSS_PACKAGES:-.gss}; fi
        mkdir "$scratch/packages"
        chmod 755 "$scratch/packages"
        while read -r hash path; do
            file=${path##*/}
            case "$file" in
                postgresql-"${release%%.*}"-*) ;;
                postgresql-*) continue ;;
            esac
            src=$packages/$file
            [ -f "$src" ] || {
                echo "Missing $src. Follow fieldwork/$script.md" >&2
                exit 2
            }
            head -c 8388608 < "$src" > "$scratch/packages/$file"
            chmod 644 "$scratch/packages/$file"
            echo "$hash  $scratch/packages/$file" | sha256sum --quiet -c -
        done < "fieldwork/$script.sha256"
        set -- --mount "type=bind,src=$scratch/packages,dst=/packages,readonly" \
            --tmpfs /runtime:size=256m,mode=0700,uid=999,gid=999,nosuid,nodev,exec "$@"
        ;;
    packages)
        # Only the two pinned archives enter the privileged installation step.
        mkdir "$scratch/packages"
        chmod 755 "$scratch/packages"
        grep -F "_${release}-" fieldwork/packages.sha256 > "$scratch/packages/checksums"
        while read -r hash file; do
            [ -f "$archives/$file" ] || exit 2
            head -c 33554432 < "$archives/$file" > "$scratch/packages/$file"
        done < "$scratch/packages/checksums"
        chmod 644 "$scratch/packages"/*
        (cd "$scratch/packages" && sha256sum -c checksums)
        set -- --user root --cap-add SYS_CHROOT --cap-add SETUID --cap-add SETGID \
            --tmpfs /stage:size=700m,nosuid,nodev,exec \
            --mount "type=bind,src=$scratch/packages,dst=/packages,readonly" "$@"
        ;;
    oauth | pgxs | modules | callbacks)
        set -- --mount "type=bind,src=$PWD/.debug/$release/opt/course,dst=/opt/course,readonly" \
            --mount "type=bind,src=$PWD/fieldwork/$script,dst=/fieldwork/$script,readonly" "$@"
        ;;
    source-build)
        set -- --mount "type=bind,src=$prefix,dst=/opt/course,readonly" "$@"
        ;;
    benchmark)
        for fixture in seed scale; do
            set -- --mount "type=bind,src=$PWD/db/$fixture.sql,dst=/fixtures/$fixture.sql,readonly" "$@"
        done
        ;;
    recovery)
        case "${TARGET:-market_closed}" in
            market_closed | late_boat) set -- -e "TARGET=${TARGET:-market_closed}" "$@" ;;
            *) exit 2 ;;
        esac
        ;;
    capstone | incidents | programs/check | projects/assess | initialize | slots | quota | patroni | integrity | pitr | settings | roles | orders | tables | partitions | views | types | functions | locale | schema | indexes | search | json | isolation | locks | routines | triggers | languages | processes | storage | heap | btree | wal | load | diagnose | planner | budget | libpq | service | pooling | replay | outbox | stream | cdc | fence | quorum | maintenance | incremental | reference | authentication | psql)
        if [ "$script" = reference ]; then
            set -- --mount "type=bind,src=$provider,dst=/fieldwork/dummy_seclabel.so,readonly" \
                --mount "type=bind,src=$PWD/fieldwork/reference,dst=/fieldwork/reference,readonly" "$@"
        fi
        if [ "$script" = libpq ]; then
            set -- --mount "type=bind,src=$clients,dst=/clients,readonly" "$@"
        fi
        if [ "$script" = patroni ]; then
            offline_pids=192
            mkdir "$scratch/patroni"
            chmod 755 "$scratch/patroni"
            while read -r hash path; do
                file=${path##*/}
                src=${PATRONI_PACKAGES:-.patroni}/$file
                [ -f "$src" ] || {
                    echo "Missing $src. Follow fieldwork/patroni.md" >&2
                    exit 2
                }
                head -c 16777216 < "$src" > "$scratch/patroni/$file"
                chmod 644 "$scratch/patroni/$file"
                echo "$hash  $scratch/patroni/$file" | sha256sum --quiet -c -
            done < fieldwork/patroni.sha256
            set -- --init --mount "type=bind,src=$scratch/patroni,dst=/packages,readonly" \
                --mount "type=bind,src=$PWD/fieldwork/patroni.py,dst=/lab.py,readonly" \
                --tmpfs /runtime:size=128m,mode=0700,uid=999,gid=999,nosuid,nodev,exec "$@"
        fi
        if [ "$script" = pooling ]; then
            mkdir "$scratch/pool"
            chmod 755 "$scratch/pool"
            while read -r hash file; do
                src=${POOL_PACKAGES:-.pgbouncer}/$file
                [ -f "$src" ] || {
                    echo "Missing $src. Follow fieldwork/pooling.md" >&2
                    exit 2
                }
                head -c 524288 < "$src" > "$scratch/pool/$file"
                chmod 644 "$scratch/pool/$file"
                echo "$hash  $scratch/pool/$file" | sha256sum -c -
            done < fieldwork/pooling.sha256
            set -- --mount "type=bind,src=$scratch/pool,dst=/packages,readonly" \
                --tmpfs /pool:size=8m,mode=0700,uid=999,gid=999,nosuid,nodev,exec "$@"
        fi
        if [ "$script" = load ]; then
            offline_memory=1792m
            offline_pids=256
        fi
        if [ "$script" = diagnose ]; then
            # One disposable inode inside a private directory. Limit every file to 64 MiB.
            disk_dir=$(mktemp -d "$PWD/.diagnose.$name.XXXXXXXX")
            : > "$disk_dir/heap"
            chmod 666 "$disk_dir/heap"
            set -- --ulimit fsize=67108864:67108864 --mount "type=bind,src=$disk_dir/heap,dst=/probe.heap" "$@"
        fi
        if [ "$script" = quota ] || [ "$script" = slots ]; then
            set -- --tmpfs /quota:size="${capacity}"m,mode=0700,uid=999,gid=999,nosuid,nodev,noexec "$@"
        fi
        if [ "$script" = storage ]; then
            offline_memory=1792m
            set -- --tmpfs /store:size=1088m,mode=0700,uid=999,gid=999,nosuid,nodev,noexec "$@"
        fi
        if [ "$script" = authentication ]; then
            set -- --mount "type=bind,src=$PWD/fieldwork/ledger-pam,dst=/etc/pam.d/ledger-pam,readonly" \
                --mount "type=bind,src=$PWD/fieldwork/pam.pl,dst=/fieldwork/pam.pl,readonly" \
                --mount "type=bind,src=$PWD/fieldwork/provider.pl,dst=/fieldwork/provider.pl,readonly" "$@"
        fi
        if [ "$script" = types ] || [ "$script" = functions ] || [ "$script" = locale ]; then
            set -- --mount "type=bind,src=$PWD/fieldwork/$script,dst=/fieldwork/$script,readonly" "$@"
        fi
        # A regular file snapshot keeps host paths and special files out of Docker.
        head -c 131072 < "$answer" > "$scratch/answer.sql"
        [ "$(wc -c < "$scratch/answer.sql")" -lt 131072 ] || exit 2
        chmod 644 "$scratch/answer.sql"
        set -- --mount "type=bind,src=$scratch/answer.sql,dst=/answer.sql,readonly" "$@"
        ;;
    availability | connections | corruption | monitoring | rollout | compare)
        case "${DRILL_ROWS:-}" in
            *[!0-9]*) exit 2 ;;
        esac
        set -- -e "DRILL_ROWS=${DRILL_ROWS:-}" "$@"
        ;;
esac

if [ "$script" = oauth ] || [ "$script" = capstone ] || [ "$script" = patch ] || [ "$script" = service ] || [ "$script" = pooling ] || [ "$script" = replay ] || [ "$script" = outbox ]; then
    node_path=$(node -p 'process.execPath')
    if [ "$script" = capstone ] || [ "$script" = oauth ]; then
        # Host file capabilities can make exec fail under --cap-drop ALL.
        cat "$node_path" > "$scratch/node"
        chmod 755 "$scratch/node"
        node_path=$scratch/node
    fi
    atomic=$(ldd "$node_path" | awk '$1=="libatomic.so.1" {print $3}')
    if [ -f "$atomic" ]; then
        set -- --mount "type=bind,src=$(realpath "$atomic"),dst=/runtime/libatomic.so.1,readonly" "$@"
    fi
    node_modules/.bin/esbuild "fieldwork/$script.cjs" --platform=node --bundle --external:pg-native \
        --outfile="$scratch/$script.cjs" --log-level=warning
    chmod 644 "$scratch/$script.cjs"
    set -- --mount "type=bind,src=$node_path,dst=/node,readonly" \
        --mount "type=bind,src=$scratch/$script.cjs,dst=/$script.cjs,readonly" "$@"
fi

# Mask the image's declared VOLUME so Docker cannot allocate an uncapped disk.
create_offline --rm --cidfile "$scratch/id" --name "$name" \
    --tmpfs "$volume":size=1m,nosuid,nodev,noexec \
    --mount "type=bind,src=$PWD/fieldwork/cluster.sh,dst=/fieldwork/cluster.sh,readonly" \
    --mount "type=bind,src=$PWD/fieldwork/$script.sh,dst=/fieldwork/$script.sh,readonly" \
    "$@" > /dev/null
echo "Fieldwork container $name" >&2
# wait is interruptible even when the calling terminal targets just this shell.
docker start -a "$(cat "$scratch/id")" &
wait "$!"
