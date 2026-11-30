-- Optimized versions of each photo and video, made by the media worker (process.go) once the original is
-- in the bucket. The original is never changed. Until they exist, the apps show the low-res preview the
-- uploader's phone sends right away, or the tiny placeholder.
ALTER TABLE media
    ADD COLUMN width            integer,
    ADD COLUMN height           integer,
    ADD COLUMN duration_s       real,
    -- A ~16 px JPEG as a data: URI, blurred by the apps while the rest loads.
    ADD COLUMN placeholder      text NOT NULL DEFAULT '',
    -- The low-res picture the uploader's phone sends before the original (any status).
    ADD COLUMN preview_key      text NOT NULL DEFAULT '',
    ADD COLUMN thumb_key        text NOT NULL DEFAULT '',
    ADD COLUMN display_key      text NOT NULL DEFAULT '',
    ADD COLUMN poster_key       text NOT NULL DEFAULT '',
    ADD COLUMN video_key        text NOT NULL DEFAULT '',
    ADD COLUMN processing       text NOT NULL DEFAULT 'pending' CHECK (processing IN ('pending', 'done', 'failed')),
    ADD COLUMN process_attempts integer NOT NULL DEFAULT 0,
    -- When the worker may (re)try: a lease while it works, a backoff after a failure.
    ADD COLUMN process_after    timestamptz NOT NULL DEFAULT now(),
    ADD COLUMN process_error    text NOT NULL DEFAULT '',
    ADD COLUMN processed_at     timestamptz;

CREATE INDEX media_to_process ON media (process_after) WHERE status = 'ready' AND processing = 'pending';
