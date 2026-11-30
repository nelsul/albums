-- The album's cover, chosen by its owner: one of its photos (cover_media_id), or a photo of its own
-- (cover_key, in the bucket). With neither, the apps show the newest photo, as before.
ALTER TABLE albums
    ADD COLUMN cover_media_id uuid REFERENCES media (id) ON DELETE SET NULL,
    ADD COLUMN cover_key      text NOT NULL DEFAULT '';

-- What happened that someone should know: a like or a comment on their photo, new photos in their
-- albums (one row per person and album, counting up while unread), someone joining their album.
CREATE TABLE notifications (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    kind        text NOT NULL CHECK (kind IN ('like', 'comment', 'media', 'joined')),
    actor_id    uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    album_id    uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    media_id    uuid REFERENCES media (id) ON DELETE CASCADE,
    comment_id  uuid REFERENCES media_comments (id) ON DELETE CASCADE,
    count       integer NOT NULL DEFAULT 1,
    created_at  timestamptz NOT NULL DEFAULT now(),
    read_at     timestamptz
);

CREATE INDEX notifications_by_user ON notifications (user_id, created_at DESC, id DESC);
CREATE INDEX notifications_unread ON notifications (user_id) WHERE read_at IS NULL;
