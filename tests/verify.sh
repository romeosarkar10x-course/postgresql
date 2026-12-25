#!/bin/sh
# Use independent Compose volumes and no published ports while exercising the API.
set -eu
cd "$(dirname "$0")/.."
usage() {
    echo "Usage: $0 [17|18|both]" >&2
    exit 2
}
[ "$#" -le 1 ] || usage
case "${1-17}" in
    17 | 17.12) releases=17.12 ;;
    18 | 18.7) releases=18.7 ;;
    both) releases="17.12 18.7" ;;
    *) usage ;;
esac

compose() {
    docker compose --env-file /dev/null -f compose.yaml -f tests/compose.yaml -p "$project" "$@"
}

verify() (
    project="ledger-qa-${1%.*}-$(date +%s)-$$"
    QA_IMAGE=$(sh manual/postgres-image.sh "$1")
    case "$1" in
        17.12)
            QA_ROOT=/var/lib/postgresql/data
            expected=170012
            ;;
        18.7)
            QA_ROOT=/var/lib/postgresql
            expected=180007
            ;;
    esac
    export QA_IMAGE QA_ROOT
    trap 'compose down --volumes --remove-orphans --rmi local' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    compose up --wait db programs
    for service in db programs; do
        actual=$(compose exec -T "$service" sh -ec 'psql -XAt -U "${POSTGRES_USER:-postgres}" -d postgres -c "SHOW server_version_num"')
        echo "$service server_version_num=$actual (expected $expected)"
        test "$actual" = "$expected"
    done
    compose run --no-deps --build --rm app node tests/smoke.ts
)

for release in $releases; do
    verify "$release"
done
