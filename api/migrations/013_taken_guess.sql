-- A photo or video with no date of its own (it came through a chat app, or it's a screenshot) used
-- to count as taken when it was sent: old photos added to an old album stood at the top of the feed.
-- Added after its album's days, it now goes with the album's first day (noon, Brazil), and
-- taken_guessed says that date is the server's guess, not the file's (guessTaken in media.go keeps
-- it right when the album's days change, and a date read from the file replaces it).
ALTER TABLE media ADD COLUMN taken_guessed boolean NOT NULL DEFAULT false;

UPDATE media m SET taken_at = (a.starts_on + time '12:00') AT TIME ZONE 'America/Sao_Paulo', taken_guessed = true
FROM albums a
WHERE a.id = m.album_id AND m.taken_at IS NULL AND m.processing <> 'pending' AND a.starts_on IS NOT NULL
    AND (m.created_at AT TIME ZONE 'America/Sao_Paulo')::date > coalesce(a.ends_on, a.starts_on) + 1;
