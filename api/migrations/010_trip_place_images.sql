-- Pictures of a place the owner adds from the phone (often saved from the internet), to see it before
-- going. They're not album photos: they live only on the place.
CREATE TABLE trip_place_images (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    place_id    uuid NOT NULL REFERENCES trip_places (id) ON DELETE CASCADE,
    key         text NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX trip_place_images_place ON trip_place_images (place_id, created_at);
