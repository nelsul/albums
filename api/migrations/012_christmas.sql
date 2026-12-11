-- Christmas albums ("Natal"): the family dinner, the office party, a Secret Santa exchange.
-- Apps older than this kind show it as "other".
ALTER TABLE albums DROP CONSTRAINT albums_kind_check;
ALTER TABLE albums ADD CONSTRAINT albums_kind_check
    CHECK (kind IN ('trip', 'wedding', 'birthday', 'day_out', 'night_out', 'christmas', 'other'));
