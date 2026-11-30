-- Every account's id and email, for matching Viagem's people (import_viagem.go). Run on the
-- account service's database; it only reads.
SET default_transaction_read_only = on;
SELECT coalesce(json_agg(json_build_object('id', id, 'email', lower(email::text)) ORDER BY id), '[]') FROM accounts;
