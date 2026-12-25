#!/bin/sh
# Build just the missing preprocessor from the same archives as the manuals.
set -eu
archives=$(realpath "${1:?directory containing the two PostgreSQL source archives}")
cd "$(dirname "$0")/.."
checksums=$PWD/manual/SHA256SUMS
(cd "$archives" && sha256sum -c "$checksums")
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p .ecpg
for release in 17.12 18.7; do
    tar -xjf "$archives/postgresql-$release.tar.bz2" -C "$scratch"
    (
        cd "$scratch/postgresql-$release"
        ./configure --without-icu --without-readline --without-zlib
        make -j2 -C src/interfaces/ecpg/preproc
    )
    install -m 755 "$scratch/postgresql-$release/src/interfaces/ecpg/preproc/ecpg" ".ecpg/$release"
done
