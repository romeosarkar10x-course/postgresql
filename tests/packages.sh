#!/bin/sh
set -eu
archives=$(realpath "${1:?directory with the four PGDG archives}")
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
run() {
    status=0
    ./fieldwork/run.sh packages "$release" "$1" "$archives" > "$scratch/run" 2>&1 || status=$?
    cat "$scratch/run"
    [ "$status" = "${2:-0}" ]
    name=$(sed -n 's/^Fieldwork container //p' "$scratch/run")
    [ -n "$name" ] && [ -z "$(docker ps -aq --filter "name=^/$name$")" ]
}
for release in 17.12 18.7; do
    major=${release%.*}
    case "$major" in
        17) version=17.12-1.pgdg13+1 ;;
        18) version=18.7-1.pgdg13+5 ;;
    esac
    for package in postgresql postgresql-client; do
        echo corrupt > "$scratch/${package}-${major}_${version}_amd64.deb"
    done
    if ./fieldwork/run.sh packages "$release" together "$scratch" > "$scratch/log" 2>&1; then exit 1; fi
    grep -F ': FAILED' "$scratch/log"
    if grep -F 'Fieldwork container' "$scratch/log"; then exit 1; fi
    # Hold a real run after the UID change. A deadline must stop it before
    # the marker, even on a machine that completes installation in under 1 s.
    (
        mkdir -p "$scratch/fieldwork" "$scratch/manual"
        cp fieldwork/run.sh fieldwork/single.sh fieldwork/offline.sh fieldwork/packages.* "$scratch/fieldwork/"
        cp manual/postgres-image.sh "$scratch/manual/"
        cd "$scratch"
        cat > fieldwork/cluster.sh << 'SLOW'
[ "$(id -un)" = postgres ]
echo 'Waiting as postgres'
sleep 7
echo 'Continued after deadline'
exit 0
SLOW
        DRILL_TIMEOUT=5 run server-first 124
        grep -Fx 'Waiting as postgres' "$scratch/run"
        if grep -E 'Continued after deadline|Verified ' "$scratch/run"; then exit 1; fi
    )
    for mode in together server-first client-first together; do
        run "$mode"
        grep -Fx 'No client or server in staged root' "$scratch/run"
        case "$mode" in
            server-first)
                grep -F "postgresql-$major depends on postgresql-client-$major" "$scratch/run"
                grep -Fx "postgresql-$major install ok unpacked" "$scratch/run"
                ;;
            client-first) grep -Fx 'Client installed without a server' "$scratch/run" ;;
        esac
        for package in postgresql postgresql-client; do
            grep -Fx "$package-$major install ok installed $version amd64" "$scratch/run"
        done
        grep -Fx "Verified /stage/usr/lib/postgresql/$major/bin/postgres $version after restart" "$scratch/run"
    done
done
