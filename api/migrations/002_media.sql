-- Photos and videos, kept as the original files people uploaded. A row is created when an
-- upload starts ('uploading') and becomes 'ready' once every part is in the bucket.
CREATE TABLE media (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    album_id       uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    uploader_id    uuid NOT NULL REFERENCES users (id),
    kind           text NOT NULL CHECK (kind IN ('photo', 'video')),
    content_type   text NOT NULL,
    size_bytes     bigint NOT NULL CHECK (size_bytes > 0),
    original_name  text NOT NULL DEFAULT '',
    -- When the photo was taken, from the phone (EXIF / video metadata). Null when unknown.
    taken_at       timestamptz,
    object_key     text NOT NULL UNIQUE,
    upload_id      text NOT NULL DEFAULT '',
    status         text NOT NULL DEFAULT 'uploading' CHECK (status IN ('uploading', 'ready')),
    created_at     timestamptz NOT NULL DEFAULT now(),
    ready_at       timestamptz
);

-- The album's feed: ready items, newest moment first.
CREATE INDEX media_album_feed ON media (album_id, (coalesce(taken_at, created_at)) DESC, id DESC) WHERE status = 'ready';
CREATE INDEX media_uploading ON media (created_at) WHERE status = 'uploading';
