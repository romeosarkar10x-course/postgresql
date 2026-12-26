#!/bin/sh
set -eu
archives=$(realpath "${1:?directory containing the two PostgreSQL source archives}")
cd "$(dirname "$0")/.."
root=$PWD
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
trap 'exit 130' HUP INT TERM
mkdir -p .libpq
for release in 17.12 18.7; do
    cp "$archives/postgresql-$release.tar.bz2" "$scratch/"
done
cd "$scratch"
sha256sum -c "$root/manual/SHA256SUMS"
for release in 17.12 18.7; do
    tar -xjf "postgresql-$release.tar.bz2"
    (
        cd "postgresql-$release"
        ./configure --without-icu --without-readline --without-zlib CFLAGS=-O0
        make -j6 -C src/interfaces/libpq
        make -j6 -C src/interfaces/ecpg all-preproc-recurse all-ecpglib-recurse
        sh "$root/fieldwork/libpq/link.sh" "$root" "$release"
    )
done
