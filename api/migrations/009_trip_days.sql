-- A trip day's own title and note in the Roteiro ("Praias do leste", what the day is about).
-- Days without a row just have no title.
CREATE TABLE trip_days (
    album_id    uuid NOT NULL REFERENCES albums (id) ON DELETE CASCADE,
    day         date NOT NULL,
    title       text NOT NULL DEFAULT '' CHECK (char_length(title) <= 120),
    note        text NOT NULL DEFAULT '' CHECK (char_length(note) <= 2000),
    PRIMARY KEY (album_id, day)
);
