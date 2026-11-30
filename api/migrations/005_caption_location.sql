-- A caption from whoever sent the photo, and where it was taken (from the file's GPS, or brought from
-- Viagem). The apps don't show a map yet; the location is kept so they can.
ALTER TABLE media
    ADD COLUMN caption text NOT NULL DEFAULT '' CHECK (char_length(caption) <= 2000),
    ADD COLUMN lat     double precision CHECK (lat BETWEEN -90 AND 90),
    ADD COLUMN lng     double precision CHECK (lng BETWEEN -180 AND 180),
    ADD CHECK ((lat IS NULL) = (lng IS NULL));
