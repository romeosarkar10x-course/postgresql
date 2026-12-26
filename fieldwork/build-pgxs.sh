#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
[ "$#" -le 1 ] || exit 2
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
for release in 17.12 18.7; do
    stage=$PWD/.debug/$release
    config=$stage/opt/course/bin/pg_config
    if [ ! -x "$config" ]; then
        [ "$#" = 1 ] || {
            echo 'Supply the source archive directory on the first build' >&2
            exit 2
        }
        mkdir -p .debug
        sh fieldwork/build-source.sh "$1" "$release" debug "$scratch/$release"
        mv "$scratch/$release" "$stage"
    fi
    examples="pgxs modules callbacks"
    if [ "$release" = 18.7 ]; then examples="$examples oauth"; fi
    for example in $examples; do
        cp -R fieldwork/$example "$scratch/build-$example-$release"
        make -C "$scratch/build-$example-$release" PG_CONFIG="$config" clean
        make -C "$scratch/build-$example-$release" PG_CONFIG="$config" install
    done
done
