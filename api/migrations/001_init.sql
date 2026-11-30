-- People come from the account service (github.com/nelsul/accounts). Each account that opens
-- Albums gets a local row, with a copy of its name, @ and photo, so albums and members can
-- point at people with foreign keys.
CREATE TABLE users (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id  uuid NOT NULL UNIQUE,
    email       text NOT NULL,
    name        text NOT NULL DEFAULT '',
    handle      text NOT NULL DEFAULT '',
    avatar_url  text NOT NULL DEFAULT '',
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);

-- An album is one event. Its kind picks the look and the extras in the apps.
CREATE TABLE albums (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    kind              text NOT NULL CHECK (kind IN ('trip', 'wedding', 'birthday', 'day_out', 'night_out', 'other')),
    title             text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 80),
    place             text NOT NULL DEFAULT '' CHECK (char_length(place) <= 120),
    starts_on         date,
    ends_on           date,
    -- Anyone with the code can join. The owner can change it to stop old links from working.
    invite_code       text NOT NULL UNIQUE,
    created_by        uuid NOT NULL REFERENCES users (id),
    created_at        timestamptz NOT NULL DEFAULT now(),
    updated_at        timestamptz NOT NULL DEFAULT now(),
    CHECK (ends_on IS NULL OR starts_on IS NULL OR ends_on >= starts_on)
);

-- Who is in an album. Exactly one owner, the person who created it.
CREATE TABLE album_members (
    album_id   uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    user_id    uuid NOT NULL REFERENCES users (id),
    role       text NOT NULL CHECK (role IN ('owner', 'member')),
    joined_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (album_id, user_id)
);

CREATE INDEX album_members_user ON album_members (user_id);
CREATE UNIQUE INDEX album_members_one_owner ON album_members (album_id) WHERE role = 'owner';
