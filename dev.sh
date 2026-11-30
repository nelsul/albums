#!/bin/sh
# Runs the API against the local Postgres (docker compose -f docker-compose.dev.yml up -d)
# and the local account service (docker compose -f accounts.dev.yml up -d --build), which
# handles login, profiles and friends. Test people Ana to Lia have fixed sessions:
#   curl -H 'Authorization: Bearer tok-ana' http://localhost:8096/api/albums
# Login codes are printed in the account service's logs:
#   docker compose -f accounts.dev.yml logs -f accounts
cd "$(dirname "$0")/api"
export DATABASE_URL=postgres://albums:albums@127.0.0.1:5437/albums
export ACCOUNTS_INTERNAL_URL=http://127.0.0.1:8093 ACCOUNTS_TOKEN=dev-internal-token
export ADDR=0.0.0.0:8096
exec go run .
