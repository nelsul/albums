-- The trip's itinerary (Roteiro): places, the stops of each day, and where people sleep.
-- Only the album's owner changes it; everyone in the album reads it.

-- A place of the trip: from OpenStreetMap search, a Google Maps link, or a pin on the map.
CREATE TABLE trip_places (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    album_id    uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    name        text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
    category    text NOT NULL DEFAULT 'passeio' CHECK (category IN ('comer', 'passeio', 'outro')),
    address     text NOT NULL DEFAULT '' CHECK (char_length(address) <= 300),
    lat         double precision NOT NULL CHECK (lat BETWEEN -90 AND 90),
    lng         double precision NOT NULL CHECK (lng BETWEEN -180 AND 180),
    hours       text NOT NULL DEFAULT '' CHECK (char_length(hours) <= 300),
    note        text NOT NULL DEFAULT '' CHECK (char_length(note) <= 2000),
    -- The Google Maps link it came from, for "Ver no Google Maps".
    link        text NOT NULL DEFAULT '' CHECK (char_length(link) <= 2000),
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX trip_places_album ON trip_places (album_id);

-- Photos added to a place by hand (the album's photos taken nearby show up by themselves).
CREATE TABLE trip_place_media (
    place_id    uuid NOT NULL REFERENCES trip_places (id) ON DELETE CASCADE,
    media_id    uuid NOT NULL REFERENCES media (id) ON DELETE CASCADE,
    added_by    uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (place_id, media_id)
);

-- One stop of a day, in order. A stop without a place keeps its label (a place deleted later, or
-- something like "Volta para casa").
CREATE TABLE trip_stops (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    album_id    uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    day         date NOT NULL,
    position    int NOT NULL,
    time        text NOT NULL DEFAULT '' CHECK (char_length(time) <= 20),
    place_id    uuid REFERENCES trip_places (id) ON DELETE SET NULL,
    label       text NOT NULL DEFAULT '' CHECK (char_length(label) <= 120),
    transport   text NOT NULL DEFAULT '' CHECK (char_length(transport) <= 40),
    note        text NOT NULL DEFAULT '' CHECK (char_length(note) <= 1000),
    visited_at  timestamptz,
    visited_by  uuid REFERENCES users (id) ON DELETE SET NULL
);

CREATE INDEX trip_stops_day ON trip_stops (album_id, day, position);

-- Where people sleep: a house, a hotel or an Airbnb, from check-in (the first night) to check-out
-- (the day they leave). Each person's day starts and ends at their own stay.
CREATE TABLE trip_stays (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    album_id    uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    kind        text NOT NULL CHECK (kind IN ('casa', 'hotel', 'airbnb')),
    name        text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
    address     text NOT NULL DEFAULT '' CHECK (char_length(address) <= 300),
    lat         double precision NOT NULL CHECK (lat BETWEEN -90 AND 90),
    lng         double precision NOT NULL CHECK (lng BETWEEN -180 AND 180),
    link        text NOT NULL DEFAULT '' CHECK (char_length(link) <= 2000),
    check_in    date,
    check_out   date,
    created_at  timestamptz NOT NULL DEFAULT now(),
    CHECK (check_out IS NULL OR check_in IS NULL OR check_out >= check_in)
);

CREATE INDEX trip_stays_album ON trip_stays (album_id);

CREATE TABLE trip_stay_guests (
    stay_id     uuid NOT NULL REFERENCES trip_stays (id) ON DELETE CASCADE,
    user_id     uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    PRIMARY KEY (stay_id, user_id)
);
