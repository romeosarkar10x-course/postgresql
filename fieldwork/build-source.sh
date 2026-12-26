#!/bin/sh
set -eu
[ "$#" = 4 ] || {
    echo 'Usage: build-source.sh ARCHIVE_DIRECTORY RELEASE 8|16|debug NEW_STAGE_DIRECTORY' >&2
    exit 2
}
archives=$(realpath "$1")
release=$2
case "$release" in 17.12 | 18.7) ;; *) exit 2 ;; esac
stage=$(realpath -m "$4")
case "$3" in
    8 | 16)
        blocks=$3
        set -- "CFLAGS=-O0"
        ;;
    debug)
        blocks=8
        set -- --enable-cassert "CFLAGS=-O0 -g"
        ;;
    *) exit 2 ;;
esac
archive=postgresql-$release.tar.bz2
cd "$(dirname "$0")/.."
image=$(sh manual/postgres-image.sh "$release")
scratch=$(mktemp -d /tmp/ledger-build.XXXXXXXX)
trap 'rm -rf "$scratch"' EXIT
trap 'exit 130' HUP INT TERM
cp "$archives/$archive" "$scratch/"
grep -F "  $archive" manual/SHA256SUMS > "$scratch/checksums"
cd "$scratch"
sha256sum -c checksums
mkdir -- "$stage"
# Resolve math symbols against the runtime ABI, even on newer build hosts.
docker run --pull never --platform linux/amd64 --rm --network none --read-only --user postgres \
    --cap-drop ALL --entrypoint cat "$image" /lib/x86_64-linux-gnu/libm.so.6 > libm.so
tar -xjf "$archive"
cd "postgresql-$release"
./configure --prefix=/opt/course --with-extra-version=-course --with-blocksize="$blocks" \
    --without-icu --without-readline --without-zlib "$@" LDFLAGS="-L$scratch"
make -j6
umask 022
make install DESTDIR="$scratch/stage"
mv "$scratch/stage/opt" "$stage/"
version=$("$stage/opt/course/bin/postgres" --version)
echo "$version"
[ "$version" = "postgres (PostgreSQL) $release-course" ]
