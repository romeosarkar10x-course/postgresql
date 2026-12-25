#!/bin/sh
# Real, opt-in Docker-socket integration test. Never load the course .env or share its volumes.
set -eu
cd "$(dirname "$0")/.."
node --test lab-manager/*.test.mjs
project="ledger-lab-qa-$(date +%s)-$$"
export TURSO_DATABASE_URL="" TURSO_AUTH_TOKEN="" LEDGER_PORT=0 LAB_IDLE_SECONDS=20
compose_lab() {
    docker compose --env-file /dev/null -p "$project" -f compose.yaml -f compose.labs.yaml "$@"
}
trap 'compose_lab down --volumes --rmi local' EXIT
docker build --network none -t ledger-compare:17-18 - < fieldwork/compare.Dockerfile
compose_lab up --build --wait --wait-timeout 120
node tests/rehearsals.ts "http://$(compose_lab port app 8000)"
node tests/migration.ts "http://$(compose_lab port app 8000)"
test -z "$(docker ps -aq --filter "label=org.nightmarket.namespace=$project")"
test -z "$(docker network ls -q --filter "label=org.nightmarket.namespace=$project")"
test -z "$(docker volume ls -q --filter "label=org.nightmarket.namespace=$project")"
