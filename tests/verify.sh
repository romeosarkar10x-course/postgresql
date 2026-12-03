#!/bin/sh
# Use independent Compose volumes and no published ports while exercising the API.
set -eu
cd "$(dirname "$0")/.."
project="ledger-qa-$(date +%s)-$$"
trap 'docker compose -p "$project" down --volumes --remove-orphans --rmi local' EXIT
docker compose -p "$project" run --build --rm app python tests/smoke.py
