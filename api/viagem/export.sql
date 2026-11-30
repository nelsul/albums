-- Exports from Viagem (curitiba-trip) what goes into the Albums album "Curitiba", as one JSON
-- document for `albums import-viagem` (import_viagem.go). Run on the Viagem database:
--   psql -At -f export.sql > viagem.json
-- It only reads. Check-ins, favorites, the itinerary and Cotinha stay out (Albums has none).
SET default_transaction_read_only = on;
SELECT json_build_object(
  'users', (SELECT coalesce(json_agg(json_build_object('id', id, 'email', lower(email)) ORDER BY id), '[]') FROM users),
  'media', (SELECT coalesce(json_agg(json_build_object(
      'id', id, 'user_id', user_id, 'kind', kind, 'mime_type', mime_type, 'size_bytes', size_bytes,
      'original_name', original_name, 'original_key', original_key, 'thumb_key', thumb_key,
      'taken_at', taken_at, 'created_at', created_at, 'caption', caption, 'lat', lat, 'lng', lng
    ) ORDER BY created_at, id), '[]') FROM media WHERE status = 'ready'),
  'likes', (SELECT coalesce(json_agg(json_build_object('user_id', user_id, 'media_id', media_id, 'created_at', created_at) ORDER BY id), '[]')
            FROM likes WHERE media_id IS NOT NULL),
  'comments', (SELECT coalesce(json_agg(json_build_object('id', id, 'user_id', user_id, 'media_id', media_id, 'body', body, 'created_at', created_at) ORDER BY created_at, id), '[]')
               FROM comments WHERE media_id IS NOT NULL)
);
