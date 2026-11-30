-- Joining an album is no longer instant:
--   - the owner invites a friend (album_invites), who accepts or declines;
--   - someone with the code or the QR asks to join (album_requests), and the owner approves or declines.
-- Until then they see only the album's cover, its name and who the owner is.
CREATE TABLE album_invites (
    album_id    uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    user_id     uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    invited_by  uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (album_id, user_id)
);

CREATE INDEX album_invites_user ON album_invites (user_id);

CREATE TABLE album_requests (
    album_id    uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    user_id     uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (album_id, user_id)
);

CREATE INDEX album_requests_user ON album_requests (user_id);

-- invite: I was invited (I'm not in the album yet); request: someone asks to join my album;
-- approved: the owner let me in.
ALTER TABLE notifications DROP CONSTRAINT notifications_kind_check;
ALTER TABLE notifications ADD CONSTRAINT notifications_kind_check
    CHECK (kind IN ('like', 'comment', 'media', 'joined', 'invite', 'request', 'approved'));
