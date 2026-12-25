#!/bin/sh
# Build PostgreSQL's regression provider for the two isolated reference servers.
set -eu
archives=$(realpath "${1:?directory containing the two PostgreSQL source archives}")
cd "$(dirname "$0")/.."
checksums=$PWD/manual/SHA256SUMS
(cd "$archives" && sha256sum -c "$checksums")
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p .seclabel
for release in 17.12 18.7; do
    tar -xjf "$archives/postgresql-$release.tar.bz2" -C "$scratch"
    (
        cd "$scratch/postgresql-$release"
        ./configure --without-icu --without-readline --without-zlib
        make -j2 -C src/backend generated-headers
        make -j2 -C src/test/modules/dummy_seclabel
    )
    install -m 755 "$scratch/postgresql-$release/src/test/modules/dummy_seclabel/dummy_seclabel.so" ".seclabel/$release.so"
done
