#!/bin/sh
# Use independent Compose volumes and no published ports while exercising the API.
set -eu
cd "$(dirname "$0")/.."
project="ledger-qa-$(date +%s)-$$"
export COMPOSE_FILE=compose.yaml:tests/compose.yaml
trap 'docker compose -p "$project" down --volumes --remove-orphans --rmi local' EXIT
docker compose -p "$project" run --build --rm app node tests/smoke.ts
