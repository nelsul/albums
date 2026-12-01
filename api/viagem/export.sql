-- Exports from Viagem (curitiba-trip) what goes into the Albums album "Curitiba", as one JSON
-- document for `albums import-viagem` (import_viagem.go). Run on the Viagem database:
--   psql -At -f export.sql > viagem.json
-- It only reads. Check-ins, favorites, places' photos and Cotinha stay out (Albums has none).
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
               FROM comments WHERE media_id IS NOT NULL),
  'roteiro', json_build_object(
    'places', (SELECT coalesce(json_agg(json_build_object('id', id, 'name', name, 'category', category, 'lat', lat, 'lng', lng,
        'address', address, 'hours', hours, 'price', price, 'description', description, 'link', link) ORDER BY id), '[]') FROM places),
    'days', (SELECT coalesce(json_agg(json_build_object('date', date, 'title', title, 'lead', lead) ORDER BY date), '[]') FROM itinerary_days),
    'stops', (SELECT coalesce(json_agg(json_build_object('id', id, 'day', day, 'position', position, 'time', time, 'place_id', place_id,
        'label', label, 'transport', transport, 'note', note, 'visited_at', visited_at, 'visited_by', visited_by) ORDER BY day, position), '[]') FROM itinerary_stops),
    'stays', (SELECT coalesce(json_agg(json_build_object('id', id, 'name', name, 'kind', kind, 'lat', lat, 'lng', lng, 'address', address,
        'link', link, 'check_in', check_in, 'check_out', check_out) ORDER BY check_in NULLS FIRST, id), '[]') FROM stays),
    'stay_guests', (SELECT coalesce(json_agg(json_build_object('stay_id', stay_id, 'user_id', user_id) ORDER BY stay_id, user_id), '[]') FROM stay_guests)
  )
);
