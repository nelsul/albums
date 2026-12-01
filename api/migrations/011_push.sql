-- Push notifications: each phone's token, and which notifications were already pushed.
CREATE TABLE device_tokens (
    token       text PRIMARY KEY CHECK (char_length(token) BETWEEN 8 AND 400),
    user_id     uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    platform    text NOT NULL CHECK (platform IN ('ios', 'android')),
    -- The app it belongs to (com.nelsul.albums or com.nelsul.albums.lite): APNs's topic.
    app         text NOT NULL CHECK (char_length(app) BETWEEN 3 AND 120),
    sandbox     boolean NOT NULL DEFAULT false,
    updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX device_tokens_user ON device_tokens (user_id);

ALTER TABLE notifications ADD COLUMN pushed_at timestamptz;
-- What exists already was seen in the apps: nothing old is pushed.
UPDATE notifications SET pushed_at = now();
