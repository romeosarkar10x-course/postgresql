#!/bin/sh
# A separate context for each pin. No course files or SQL enter the build.
set -eu
archives=$(realpath "${1:?directory containing the eleven language archives}")
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p .languages
for release in 17.12 18.7; do
    image=$(sh manual/postgres-image.sh "$release")
    docker image inspect "$image" > /dev/null
    context=$scratch/$release
    mkdir "$context"
    awk -v pin="_$release-" '$2 ~ /^lib/ || index($2,pin)' fieldwork/languages.sha256 > "$context/checksums"
    while read -r hash file; do
        head -c 4194304 < "$archives/$file" > "$context/$file"
    done < "$context/checksums"
    (cd "$context" && sha256sum -c checksums)
    echo "FROM $image" > "$context/Dockerfile"
    cat >> "$context/Dockerfile" << 'BUILD'
COPY *.deb checksums /tmp/
RUN cd /tmp && sha256sum -c checksums && for package in *.deb; do dpkg-deb -x "$package" / || exit 1; done
BUILD
    timeout -k 3 90 docker build --platform linux/amd64 --quiet --network none "$context" > "$scratch/id"
    docker image inspect --format '{{.Id}}' "$(cat "$scratch/id")" > ".languages/$release"
done
