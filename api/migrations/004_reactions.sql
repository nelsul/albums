-- Likes and comments on photos and videos. They go away with the photo (and with the album).
CREATE TABLE media_likes (
    media_id   uuid NOT NULL REFERENCES media (id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (media_id, user_id)
);

CREATE TABLE media_comments (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    media_id   uuid NOT NULL REFERENCES media (id) ON DELETE CASCADE,
    author_id  uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    body       text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 1000),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX media_comments_by_media ON media_comments (media_id, created_at);
