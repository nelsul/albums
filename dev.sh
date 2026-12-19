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
# SeaweedFS from docker-compose.dev.yml. Phones on the same Wi-Fi reach it at the Mac's address:
# set S3_ENDPOINT=<mac ip>:8336 so the signed upload URLs point there.
export S3_ENDPOINT=${S3_ENDPOINT:-127.0.0.1:8336} S3_ACCESS_KEY=albums S3_SECRET_KEY=albums-dev-secret
export S3_BUCKET=albums S3_USE_SSL=false S3_REGION=us-east-1 S3_CREATE_BUCKET=true
export ADDR=0.0.0.0:8096
exec go run . "$@"
