#!/bin/sh
# Brings Viagem (viagem.nelsul.com) into the Albums album "Curitiba" (api/import_viagem.go).
# Runs on the VPS, after the importer is deployed, from the deployed folder:
#
#   IMPORT_OWNER_EMAIL=<owner's email> sh ~/apps/albums/api/viagem/import-on-server.sh             # only checks and counts
#   IMPORT_OWNER_EMAIL=<owner's email> APPLY=true sh ~/apps/albums/api/viagem/import-on-server.sh  # imports
#
# With COPY_S3_ACCESS_KEY and COPY_S3_SECRET_KEY, an R2 key that can read Viagem's bucket and write
# Albums', the files are copied inside R2. Without it they stream through the server (slower).
#
# It reads Viagem's database and the account service's (read-only, to match people by email) and
# Viagem's bucket; it never changes either. Running it
# again skips what is already in Albums. The media worker of the running API then makes the
# Albums versions of every photo and video (the videos take a while).
set -eu

: "${IMPORT_OWNER_EMAIL:?set IMPORT_OWNER_EMAIL: the account that will own the album}"
ALBUMS_DIR=${ALBUMS_DIR:-$HOME/apps/albums}
VIAGEM_DIR=${VIAGEM_DIR:-$HOME/apps/viagem}
VIAGEM_DB=${VIAGEM_DB:-viagem-db-1}
ACCOUNTS_DB=${ACCOUNTS_DB:-accounts-db-1}
EXPORT="$ALBUMS_DIR/viagem-export.json"
ACCOUNTS="$ALBUMS_DIR/viagem-accounts.json"

# Viagem's bucket, from its .env (values are never printed).
val() { sed -n "s/^$1=//p" "$VIAGEM_DIR/.env" | tail -n 1 | tr -d '"'"'"'\r'; }
VIAGEM_S3_BUCKET=$(val R2_BUCKET)
VIAGEM_S3_ACCESS_KEY=$(val R2_ACCESS_KEY_ID)
VIAGEM_S3_SECRET_KEY=$(val R2_SECRET_ACCESS_KEY)
VIAGEM_S3_ENDPOINT="$(val R2_ACCOUNT_ID).r2.cloudflarestorage.com"
for v in VIAGEM_S3_BUCKET VIAGEM_S3_ACCESS_KEY VIAGEM_S3_SECRET_KEY; do
	eval "[ -n \"\$$v\" ]" || { echo "missing $v in $VIAGEM_DIR/.env" >&2; exit 1; }
done
export VIAGEM_S3_BUCKET VIAGEM_S3_ACCESS_KEY VIAGEM_S3_SECRET_KEY VIAGEM_S3_ENDPOINT IMPORT_OWNER_EMAIL
export IMPORT_APPLY="${APPLY:-false}"
COPY_KEY_ENV=""
if [ -n "${COPY_S3_ACCESS_KEY:-}" ] && [ -n "${COPY_S3_SECRET_KEY:-}" ]; then
	# The import's own container uses this key for the Albums bucket; the running API keeps its own.
	export S3_ACCESS_KEY="$COPY_S3_ACCESS_KEY" S3_SECRET_KEY="$COPY_S3_SECRET_KEY"
	COPY_KEY_ENV="-e S3_ACCESS_KEY -e S3_SECRET_KEY"
fi

# The exports: one JSON document each (the last line; the first is the read-only SET).
# The files hold emails: they go away when this ends, however it ends.
trap 'rm -f "$EXPORT" "$ACCOUNTS"' EXIT
psql_json() { docker exec -i "$1" sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -At -v ON_ERROR_STOP=1' < "$2" | tail -n 1; }
psql_json "$VIAGEM_DB" "$ALBUMS_DIR/api/viagem/export.sql" > "$EXPORT"
psql_json "$ACCOUNTS_DB" "$ALBUMS_DIR/api/viagem/accounts.sql" > "$ACCOUNTS"
# The app runs as another user inside the container.
chmod 644 "$EXPORT" "$ACCOUNTS"

cd "$ALBUMS_DIR"
docker compose run --rm --no-deps \
	-v "$EXPORT:/tmp/viagem.json:ro" -e VIAGEM_EXPORT=/tmp/viagem.json \
	-v "$ACCOUNTS:/tmp/accounts.json:ro" -e VIAGEM_ACCOUNTS=/tmp/accounts.json \
	-e VIAGEM_S3_BUCKET -e VIAGEM_S3_ENDPOINT -e VIAGEM_S3_ACCESS_KEY -e VIAGEM_S3_SECRET_KEY \
	-e IMPORT_OWNER_EMAIL -e IMPORT_APPLY $COPY_KEY_ENV \
	app /app/albums import-viagem
