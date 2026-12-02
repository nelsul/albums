package main

import (
	"context"
	"fmt"
	"io"
	"math"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
)

// The trip's itinerary (Roteiro): places, each day's stops, and where people sleep. Everyone in the
// album reads it; only the owner changes it and marks "Fomos!". Anyone can add their photos to a place.

type TripPlace struct {
	ID       string   `json:"id"`
	Name     string   `json:"name"`
	Category string   `json:"category"` // comer, passeio, outro
	Address  string   `json:"address"`
	Lat      float64  `json:"lat"`
	Lng      float64  `json:"lng"`
	Hours    string   `json:"hours"`
	Note     string   `json:"note"`
	Link     string   `json:"link"`
	Photos   []string `json:"photos"` // media ids: added by hand first, then the album's photos taken nearby
	// Pictures the owner added to the place (not album photos), oldest first; signed URLs.
	Images []PlaceImage `json:"images"`
}

type PlaceImage struct {
	ID  string `json:"id"`
	URL string `json:"url"`
}

type TripStop struct {
	ID        string     `json:"id"`
	Day       string     `json:"day"` // YYYY-MM-DD
	Time      string     `json:"time"`
	PlaceID   *string    `json:"place_id"`
	Label     string     `json:"label"`
	Transport string     `json:"transport"`
	Note      string     `json:"note"`
	VisitedAt *time.Time `json:"visited_at"`
}

type TripStay struct {
	ID       string   `json:"id"`
	Kind     string   `json:"kind"` // casa, hotel, airbnb
	Name     string   `json:"name"`
	Address  string   `json:"address"`
	Lat      float64  `json:"lat"`
	Lng      float64  `json:"lng"`
	Link     string   `json:"link"`
	CheckIn  *string  `json:"check_in"`
	CheckOut *string  `json:"check_out"`
	Guests   []string `json:"guests"` // user ids
}

// TripDay is a day's own title and note; days without one aren't listed.
type TripDay struct {
	Day   string `json:"day"`
	Title string `json:"title"`
	Note  string `json:"note"`
}

type Roteiro struct {
	Places []TripPlace `json:"places"`
	Stops  []TripStop  `json:"stops"`
	Stays  []TripStay  `json:"stays"`
	Days   []TripDay   `json:"days"`
}

// nearbyMeters: an album photo taken this close to a place shows up in the place's photos.
const nearbyMeters = 150

func (a *App) handleGetRoteiro(w http.ResponseWriter, r *http.Request) {
	al, ok := a.memberAlbum(w, r)
	if !ok {
		return
	}
	out, err := a.loadRoteiro(r.Context(), al.ID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, out)
}

func (a *App) loadRoteiro(ctx context.Context, albumID string) (Roteiro, error) {
	out := Roteiro{Places: []TripPlace{}, Stops: []TripStop{}, Stays: []TripStay{}, Days: []TripDay{}}
	rows, err := a.db.Query(ctx, `SELECT id, name, category, address, lat, lng, hours, note, link
		FROM trip_places WHERE album_id = $1 ORDER BY created_at`, albumID)
	if err != nil {
		return out, err
	}
	out.Places, err = pgx.CollectRows(rows, func(row pgx.CollectableRow) (TripPlace, error) {
		p := TripPlace{Photos: []string{}, Images: []PlaceImage{}}
		return p, row.Scan(&p.ID, &p.Name, &p.Category, &p.Address, &p.Lat, &p.Lng, &p.Hours, &p.Note, &p.Link)
	})
	if err != nil {
		return out, err
	}
	if out.Places == nil {
		out.Places = []TripPlace{}
	}
	if err := a.fillPlacePhotos(ctx, albumID, out.Places); err != nil {
		return out, err
	}
	if err := a.fillPlaceImages(ctx, albumID, out.Places); err != nil {
		return out, err
	}

	rows, err = a.db.Query(ctx, `SELECT id, day::text, time, place_id, label, transport, note, visited_at
		FROM trip_stops WHERE album_id = $1 ORDER BY day, position`, albumID)
	if err != nil {
		return out, err
	}
	out.Stops, err = pgx.CollectRows(rows, func(row pgx.CollectableRow) (TripStop, error) {
		var s TripStop
		return s, row.Scan(&s.ID, &s.Day, &s.Time, &s.PlaceID, &s.Label, &s.Transport, &s.Note, &s.VisitedAt)
	})
	if err != nil {
		return out, err
	}
	if out.Stops == nil {
		out.Stops = []TripStop{}
	}

	rows, err = a.db.Query(ctx, `SELECT s.id, s.kind, s.name, s.address, s.lat, s.lng, s.link, s.check_in::text, s.check_out::text,
			coalesce(array_agg(g.user_id::text) FILTER (WHERE g.user_id IS NOT NULL), '{}')
		FROM trip_stays s LEFT JOIN trip_stay_guests g ON g.stay_id = s.id
		WHERE s.album_id = $1 GROUP BY s.id ORDER BY s.check_in NULLS FIRST, s.created_at`, albumID)
	if err != nil {
		return out, err
	}
	out.Stays, err = pgx.CollectRows(rows, func(row pgx.CollectableRow) (TripStay, error) {
		var s TripStay
		return s, row.Scan(&s.ID, &s.Kind, &s.Name, &s.Address, &s.Lat, &s.Lng, &s.Link, &s.CheckIn, &s.CheckOut, &s.Guests)
	})
	if err != nil {
		return out, err
	}
	if out.Stays == nil {
		out.Stays = []TripStay{}
	}
	rows, err = a.db.Query(ctx, `SELECT day::text, title, note FROM trip_days WHERE album_id = $1 AND (title <> '' OR note <> '') ORDER BY day`, albumID)
	if err != nil {
		return out, err
	}
	out.Days, err = pgx.CollectRows(rows, func(row pgx.CollectableRow) (TripDay, error) {
		var d TripDay
		return d, row.Scan(&d.Day, &d.Title, &d.Note)
	})
	if out.Days == nil {
		out.Days = []TripDay{}
	}
	return out, err
}

// fillPlacePhotos: the photos added by hand, newest first, then the album's photos taken nearby.
func (a *App) fillPlacePhotos(ctx context.Context, albumID string, places []TripPlace) error {
	if len(places) == 0 {
		return nil
	}
	index := map[string]int{}
	for i, p := range places {
		index[p.ID] = i
	}
	rows, err := a.db.Query(ctx, `SELECT pm.place_id, pm.media_id FROM trip_place_media pm
		JOIN trip_places p ON p.id = pm.place_id JOIN media m ON m.id = pm.media_id
		WHERE p.album_id = $1 AND m.status = 'ready' ORDER BY pm.created_at DESC`, albumID)
	if err != nil {
		return err
	}
	seen := map[string]map[string]bool{}
	for rows.Next() {
		var pid, mid string
		if err := rows.Scan(&pid, &mid); err != nil {
			rows.Close()
			return err
		}
		i := index[pid]
		if seen[pid] == nil {
			seen[pid] = map[string]bool{}
		}
		seen[pid][mid] = true
		places[i].Photos = append(places[i].Photos, mid)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return err
	}

	rows, err = a.db.Query(ctx, `SELECT id, lat, lng FROM media
		WHERE album_id = $1 AND status = 'ready' AND lat IS NOT NULL ORDER BY coalesce(taken_at, created_at) DESC`, albumID)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var id string
		var lat, lng float64
		if err := rows.Scan(&id, &lat, &lng); err != nil {
			return err
		}
		for i := range places {
			p := &places[i]
			if !seen[p.ID][id] && distanceM(lat, lng, p.Lat, p.Lng) <= nearbyMeters {
				p.Photos = append(p.Photos, id)
			}
		}
	}
	return rows.Err()
}

func distanceM(lat1, lng1, lat2, lng2 float64) float64 {
	const r = 6371000.0
	rad := math.Pi / 180
	dLat, dLng := (lat2-lat1)*rad, (lng2-lng1)*rad
	h := math.Sin(dLat/2)*math.Sin(dLat/2) + math.Cos(lat1*rad)*math.Cos(lat2*rad)*math.Sin(dLng/2)*math.Sin(dLng/2)
	return 2 * r * math.Asin(math.Sqrt(h))
}

// ── Places (owner) ──

type placeIn struct {
	Name     *string  `json:"name"`
	Category *string  `json:"category"`
	Address  *string  `json:"address"`
	Lat      *float64 `json:"lat"`
	Lng      *float64 `json:"lng"`
	Hours    *string  `json:"hours"`
	Note     *string  `json:"note"`
	Link     *string  `json:"link"`
}

func validCoords(lat, lng float64) bool { return lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180 }

// validate trims the name and returns what's wrong with the place, in Portuguese, or "".
func (in *placeIn) validate(creating bool) string {
	if creating && (in.Name == nil || in.Lat == nil || in.Lng == nil) {
		return "Falta o nome ou a posição do lugar."
	}
	if in.Name != nil {
		n := strings.TrimSpace(*in.Name)
		if n == "" || len([]rune(n)) > 120 {
			return "O nome do lugar deve ter de 1 a 120 caracteres."
		}
		in.Name = &n
	}
	if in.Category != nil && *in.Category != "comer" && *in.Category != "passeio" && *in.Category != "outro" {
		return "Categoria inválida."
	}
	if (in.Lat == nil) != (in.Lng == nil) || (in.Lat != nil && !validCoords(*in.Lat, *in.Lng)) {
		return "Posição inválida."
	}
	if in.Link != nil && *in.Link != "" && !strings.HasPrefix(*in.Link, "https://") {
		return "O link deve começar com https://."
	}
	return ""
}

func (in *placeIn) check(w http.ResponseWriter, creating bool) bool {
	if msg := in.validate(creating); msg != "" {
		writeError(w, 400, msg)
		return false
	}
	return true
}

func (a *App) handleAddPlace(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	var in placeIn
	if !decodeJSON(w, r, &in) || !in.check(w, true) {
		return
	}
	id, err := a.insertPlace(r.Context(), al.ID, in)
	if err != nil {
		a.badInput(w, r, err)
		return
	}
	a.writePlace(w, r, al.ID, id, 201)
}

// insertPlace adds a place that passed validate(true) and returns its id.
func (a *App) insertPlace(ctx context.Context, albumID string, in placeIn) (string, error) {
	str := func(p *string, def string) string {
		if p == nil {
			return def
		}
		return strings.TrimSpace(*p)
	}
	var id string
	err := a.db.QueryRow(ctx, `INSERT INTO trip_places (album_id, name, category, address, lat, lng, hours, note, link)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING id`,
		albumID, *in.Name, str(in.Category, "passeio"), str(in.Address, ""), *in.Lat, *in.Lng, str(in.Hours, ""), str(in.Note, ""), str(in.Link, "")).Scan(&id)
	return id, err
}

func (a *App) handleUpdatePlace(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	pid, ok := pathID(w, r, "placeId")
	if !ok {
		return
	}
	var in placeIn
	if !decodeJSON(w, r, &in) || !in.check(w, false) {
		return
	}
	tag, err := a.db.Exec(r.Context(), `UPDATE trip_places SET
			name = coalesce($3, name), category = coalesce($4, category), address = coalesce($5, address),
			lat = coalesce($6, lat), lng = coalesce($7, lng), hours = coalesce($8, hours), note = coalesce($9, note), link = coalesce($10, link)
		WHERE id = $1 AND album_id = $2`, pid, al.ID, in.Name, in.Category, in.Address, in.Lat, in.Lng, in.Hours, in.Note, in.Link)
	if err != nil {
		a.badInput(w, r, err)
		return
	}
	if tag.RowsAffected() == 0 {
		writeError(w, 404, "Lugar não encontrado.")
		return
	}
	a.writePlace(w, r, al.ID, pid, 200)
}

func (a *App) handleDeletePlace(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	pid, ok := pathID(w, r, "placeId")
	if !ok {
		return
	}
	ctx := r.Context()
	images := a.placeImageKeys(ctx, al.ID, pid)
	// Stops that used it keep its name as their label.
	if _, err := a.db.Exec(ctx, `UPDATE trip_stops s SET label = p.name FROM trip_places p
		WHERE s.place_id = p.id AND p.id = $1 AND p.album_id = $2 AND s.label = ''`, pid, al.ID); err != nil {
		a.serverError(w, r, err)
		return
	}
	tag, err := a.db.Exec(ctx, `DELETE FROM trip_places WHERE id = $1 AND album_id = $2`, pid, al.ID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if tag.RowsAffected() == 0 {
		writeError(w, 404, "Lugar não encontrado.")
		return
	}
	a.removeKeys(ctx, images)
	w.WriteHeader(204)
}

func (a *App) writePlace(w http.ResponseWriter, r *http.Request, albumID, placeID string, status int) {
	rt, err := a.loadRoteiro(r.Context(), albumID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	for _, p := range rt.Places {
		if p.ID == placeID {
			writeJSON(w, status, p)
			return
		}
	}
	writeError(w, 404, "Lugar não encontrado.")
}

// badInput turns a database check violation into a 400; anything else is a server error.
func (a *App) badInput(w http.ResponseWriter, r *http.Request, err error) {
	if strings.Contains(err.Error(), "SQLSTATE 23514") || strings.Contains(err.Error(), "SQLSTATE 22") {
		writeError(w, 400, "Algum campo é longo demais ou inválido.")
		return
	}
	a.serverError(w, r, err)
}

// ── Photos of a place (anyone in the album, with photos of the album) ──

func (a *App) handleAddPlacePhoto(w http.ResponseWriter, r *http.Request) {
	al, ok := a.memberAlbum(w, r)
	if !ok {
		return
	}
	pid, ok := pathID(w, r, "placeId")
	if !ok {
		return
	}
	var in struct {
		MediaID string `json:"media_id"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	if !uuidRe.MatchString(in.MediaID) {
		writeError(w, 400, "Foto inválida.")
		return
	}
	tag, err := a.db.Exec(r.Context(), `INSERT INTO trip_place_media (place_id, media_id, added_by)
		SELECT p.id, m.id, $4 FROM trip_places p JOIN media m ON m.album_id = p.album_id
		WHERE p.id = $1 AND p.album_id = $2 AND m.id = $3
		ON CONFLICT DO NOTHING`, pid, al.ID, in.MediaID, currentUser(r.Context()))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if tag.RowsAffected() == 0 {
		var exists bool
		_ = a.db.QueryRow(r.Context(), `SELECT EXISTS (SELECT 1 FROM trip_place_media WHERE place_id = $1 AND media_id = $2)`, pid, in.MediaID).Scan(&exists)
		if !exists {
			writeError(w, 404, "Lugar ou foto não encontrados neste álbum.")
			return
		}
	}
	w.WriteHeader(204)
}

// handleRemovePlacePhoto: whoever added it, or the owner.
func (a *App) handleRemovePlacePhoto(w http.ResponseWriter, r *http.Request) {
	al, ok := a.memberAlbum(w, r)
	if !ok {
		return
	}
	pid, ok := pathID(w, r, "placeId")
	if !ok {
		return
	}
	mid, ok := pathID(w, r, "mediaId")
	if !ok {
		return
	}
	tag, err := a.db.Exec(r.Context(), `DELETE FROM trip_place_media pm USING trip_places p
		WHERE pm.place_id = p.id AND p.id = $1 AND p.album_id = $2 AND pm.media_id = $3 AND ($4 OR pm.added_by = $5)`,
		pid, al.ID, mid, al.Role == "owner", currentUser(r.Context()))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if tag.RowsAffected() == 0 {
		writeError(w, 404, "Foto não encontrada neste lugar.")
		return
	}
	w.WriteHeader(204)
}

// ── Days (owner) ──

var dayRe = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)

type stopIn struct {
	ID        *string `json:"id"`
	Time      string  `json:"time"`
	PlaceID   *string `json:"place_id"`
	Label     string  `json:"label"`
	Transport string  `json:"transport"`
	Note      string  `json:"note"`
}

// handlePutDay replaces a day's stops, in the order sent. Stops sent with their id keep their id and
// "Fomos!"; a stop of another day sent with its id moves here (it leaves that day).
func (a *App) handlePutDay(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	day := chi.URLParam(r, "day")
	if !dayRe.MatchString(day) {
		writeError(w, 404, "Dia inválido.")
		return
	}
	var in struct {
		Stops []stopIn `json:"stops"`
		// The day's title and note; left out, they stay as they are.
		Title *string `json:"title"`
		Note  *string `json:"note"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	if len(in.Stops) > 40 {
		writeError(w, 400, "Um dia tem no máximo 40 paradas.")
		return
	}
	// The stops sent with an id: kept as they were, from this day or moved from another.
	sent := []string{}
	for _, s := range in.Stops {
		if (s.PlaceID == nil || *s.PlaceID == "") && strings.TrimSpace(s.Label) == "" {
			writeError(w, 400, "Cada parada precisa de um lugar ou de um nome.")
			return
		}
		if s.PlaceID != nil && *s.PlaceID != "" && !uuidRe.MatchString(*s.PlaceID) {
			writeError(w, 400, "Lugar inválido.")
			return
		}
		if s.ID != nil && *s.ID != "" {
			if !uuidRe.MatchString(*s.ID) {
				writeError(w, 400, "Parada inválida.")
				return
			}
			sent = append(sent, *s.ID)
		}
	}
	ctx := r.Context()
	err := pgx.BeginFunc(ctx, a.db, func(tx pgx.Tx) error {
		// What was ticked stays ticked when the same stop comes back, on this day or from another.
		visited := map[string][2]any{}
		rows, err := tx.Query(ctx, `SELECT id, visited_at, visited_by FROM trip_stops
			WHERE album_id = $1 AND (day = $2 OR id::text = ANY($3))`, al.ID, day, sent)
		if err != nil {
			return err
		}
		for rows.Next() {
			var id string
			var at *time.Time
			var by *string
			if err := rows.Scan(&id, &at, &by); err != nil {
				rows.Close()
				return err
			}
			visited[id] = [2]any{at, by}
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `DELETE FROM trip_stops WHERE album_id = $1 AND (day = $2 OR id::text = ANY($3))`, al.ID, day, sent); err != nil {
			return err
		}
		if in.Title != nil || in.Note != nil {
			if _, err := tx.Exec(ctx, `INSERT INTO trip_days (album_id, day, title, note) VALUES ($1, $2, coalesce($3, ''), coalesce($4, ''))
				ON CONFLICT (album_id, day) DO UPDATE SET title = coalesce($3, trip_days.title), note = coalesce($4, trip_days.note)`,
				al.ID, day, trimPtr(in.Title), trimPtr(in.Note)); err != nil {
				return err
			}
		}
		for i, s := range in.Stops {
			var place *string
			if s.PlaceID != nil && *s.PlaceID != "" {
				var ok bool
				if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM trip_places WHERE id = $1 AND album_id = $2)`, *s.PlaceID, al.ID).Scan(&ok); err != nil {
					return err
				}
				if !ok {
					return errBadPlace
				}
				place = s.PlaceID
			}
			// A stop that was there keeps its id (once: the same id sent twice makes a new stop).
			var id, at, by any
			if s.ID != nil {
				if v, ok := visited[*s.ID]; ok {
					id, at, by = *s.ID, v[0], v[1]
					delete(visited, *s.ID)
				}
			}
			if _, err := tx.Exec(ctx, `INSERT INTO trip_stops (id, album_id, day, position, time, place_id, label, transport, note, visited_at, visited_by)
				VALUES (coalesce($1::uuid, gen_random_uuid()), $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
				id, al.ID, day, i, strings.TrimSpace(s.Time), place, strings.TrimSpace(s.Label), strings.TrimSpace(s.Transport), strings.TrimSpace(s.Note), at, by); err != nil {
				return err
			}
		}
		return nil
	})
	if err == errBadPlace {
		writeError(w, 400, "Esse lugar não é deste álbum.")
		return
	}
	if err != nil {
		a.badInput(w, r, err)
		return
	}
	rt, err := a.loadRoteiro(ctx, al.ID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, rt)
}

var errBadPlace = &placeError{}

type placeError struct{}

func (*placeError) Error() string { return "place not in album" }

// handleVisited: "Fomos!", one tick for the whole group. Only the owner marks it.
func (a *App) handleVisited(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	sid, ok := pathID(w, r, "stopId")
	if !ok {
		return
	}
	var in struct {
		Visited bool `json:"visited"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	var at *time.Time
	err := a.db.QueryRow(r.Context(), `UPDATE trip_stops SET
			visited_at = CASE WHEN $3 THEN coalesce(visited_at, now()) END,
			visited_by = CASE WHEN $3 THEN coalesce(visited_by, $4) END
		WHERE id = $1 AND album_id = $2 RETURNING visited_at`, sid, al.ID, in.Visited, currentUser(r.Context())).Scan(&at)
	if isNoRows(err) {
		writeError(w, 404, "Parada não encontrada.")
		return
	}
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, map[string]any{"visited_at": at})
}

// ── Stays (owner) ──

type stayIn struct {
	Kind     *string  `json:"kind"`
	Name     *string  `json:"name"`
	Address  *string  `json:"address"`
	Lat      *float64 `json:"lat"`
	Lng      *float64 `json:"lng"`
	Link     *string  `json:"link"`
	CheckIn  *string  `json:"check_in"`
	CheckOut *string  `json:"check_out"`
	Guests   []string `json:"guests"`
}

func (in *stayIn) check(w http.ResponseWriter, creating bool) bool {
	if creating && (in.Kind == nil || in.Name == nil || in.Lat == nil || in.Lng == nil) {
		writeError(w, 400, "Falta o tipo, o nome ou a posição da hospedagem.")
		return false
	}
	if in.Kind != nil && *in.Kind != "casa" && *in.Kind != "hotel" && *in.Kind != "airbnb" {
		writeError(w, 400, "Tipo de hospedagem inválido.")
		return false
	}
	if in.Name != nil {
		n := strings.TrimSpace(*in.Name)
		if n == "" {
			writeError(w, 400, "Dê um nome para a hospedagem.")
			return false
		}
		in.Name = &n
	}
	if (in.Lat == nil) != (in.Lng == nil) || (in.Lat != nil && !validCoords(*in.Lat, *in.Lng)) {
		writeError(w, 400, "Posição inválida.")
		return false
	}
	for _, d := range []*string{in.CheckIn, in.CheckOut} {
		if d != nil && *d != "" && !dayRe.MatchString(*d) {
			writeError(w, 400, "Data inválida.")
			return false
		}
	}
	for _, g := range in.Guests {
		if !uuidRe.MatchString(g) {
			writeError(w, 400, "Pessoa inválida.")
			return false
		}
	}
	return true
}

func emptyNil(s *string) *string {
	if s == nil || *s == "" {
		return nil
	}
	return s
}

func (a *App) handleAddStay(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	var in stayIn
	if !decodeJSON(w, r, &in) || !in.check(w, true) {
		return
	}
	ctx := r.Context()
	var id string
	err := pgx.BeginFunc(ctx, a.db, func(tx pgx.Tx) error {
		addr, link := "", ""
		if in.Address != nil {
			addr = strings.TrimSpace(*in.Address)
		}
		if in.Link != nil {
			link = strings.TrimSpace(*in.Link)
		}
		if err := tx.QueryRow(ctx, `INSERT INTO trip_stays (album_id, kind, name, address, lat, lng, link, check_in, check_out)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING id`,
			al.ID, *in.Kind, *in.Name, addr, *in.Lat, *in.Lng, link, emptyNil(in.CheckIn), emptyNil(in.CheckOut)).Scan(&id); err != nil {
			return err
		}
		return setGuests(ctx, tx, al.ID, id, in.Guests)
	})
	if err != nil {
		a.badInput(w, r, err)
		return
	}
	a.writeStay(w, r, al.ID, id, 201)
}

func (a *App) handleUpdateStay(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	sid, ok := pathID(w, r, "stayId")
	if !ok {
		return
	}
	var in stayIn
	if !decodeJSON(w, r, &in) || !in.check(w, false) {
		return
	}
	ctx := r.Context()
	found := false
	err := pgx.BeginFunc(ctx, a.db, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx, `UPDATE trip_stays SET kind = coalesce($3, kind), name = coalesce($4, name), address = coalesce($5, address),
				lat = coalesce($6, lat), lng = coalesce($7, lng), link = coalesce($8, link),
				check_in = CASE WHEN $9::text IS NULL THEN check_in WHEN $9 = '' THEN NULL ELSE $9::date END,
				check_out = CASE WHEN $10::text IS NULL THEN check_out WHEN $10 = '' THEN NULL ELSE $10::date END
			WHERE id = $1 AND album_id = $2`, sid, al.ID, in.Kind, in.Name, in.Address, in.Lat, in.Lng, in.Link, in.CheckIn, in.CheckOut)
		if err != nil || tag.RowsAffected() == 0 {
			return err
		}
		found = true
		if in.Guests != nil {
			return setGuests(ctx, tx, al.ID, sid, in.Guests)
		}
		return nil
	})
	if err != nil {
		a.badInput(w, r, err)
		return
	}
	if !found {
		writeError(w, 404, "Hospedagem não encontrada.")
		return
	}
	a.writeStay(w, r, al.ID, sid, 200)
}

func (a *App) handleDeleteStay(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	sid, ok := pathID(w, r, "stayId")
	if !ok {
		return
	}
	tag, err := a.db.Exec(r.Context(), `DELETE FROM trip_stays WHERE id = $1 AND album_id = $2`, sid, al.ID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if tag.RowsAffected() == 0 {
		writeError(w, 404, "Hospedagem não encontrada.")
		return
	}
	w.WriteHeader(204)
}

// setGuests replaces who sleeps in a stay: only people in the album count.
func setGuests(ctx context.Context, tx pgx.Tx, albumID, stayID string, guests []string) error {
	if _, err := tx.Exec(ctx, `DELETE FROM trip_stay_guests WHERE stay_id = $1`, stayID); err != nil {
		return err
	}
	if len(guests) == 0 {
		return nil
	}
	_, err := tx.Exec(ctx, `INSERT INTO trip_stay_guests (stay_id, user_id)
		SELECT $1, m.user_id FROM album_members m WHERE m.album_id = $2 AND m.user_id::text = ANY($3)
		ON CONFLICT DO NOTHING`, stayID, albumID, guests)
	return err
}

func (a *App) writeStay(w http.ResponseWriter, r *http.Request, albumID, stayID string, status int) {
	rt, err := a.loadRoteiro(r.Context(), albumID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	for _, s := range rt.Stays {
		if s.ID == stayID {
			writeJSON(w, status, s)
			return
		}
	}
	writeError(w, 404, "Hospedagem não encontrada.")
}

func trimPtr(s *string) *string {
	if s == nil {
		return nil
	}
	t := strings.TrimSpace(*s)
	return &t
}

// ── Pictures of a place (owner) ──

const (
	maxPlaceImageBytes = 4 << 20
	maxPlaceImages     = 12
)

func (a *App) fillPlaceImages(ctx context.Context, albumID string, places []TripPlace) error {
	if len(places) == 0 {
		return nil
	}
	index := map[string]int{}
	for i, p := range places {
		index[p.ID] = i
	}
	rows, err := a.db.Query(ctx, `SELECT i.id, i.place_id, i.key FROM trip_place_images i JOIN trip_places p ON p.id = i.place_id
		WHERE p.album_id = $1 ORDER BY i.created_at, i.id`, albumID)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var id, pid, key string
		if err := rows.Scan(&id, &pid, &key); err != nil {
			return err
		}
		u, err := a.store.GetURL(ctx, key)
		if err != nil {
			return err
		}
		i := index[pid]
		places[i].Images = append(places[i].Images, PlaceImage{ID: id, URL: u})
	}
	return rows.Err()
}

// POST /albums/{id}/roteiro/places/{placeId}/images, body: a JPEG or WEBP (≤ 4 MB) → the place.
func (a *App) handleAddPlaceImage(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	pid, ok := pathID(w, r, "placeId")
	if !ok {
		return
	}
	ctx := r.Context()
	ctype := strings.ToLower(strings.TrimSpace(strings.Split(r.Header.Get("Content-Type"), ";")[0]))
	if placeImageExt[ctype] == "" {
		writeError(w, 400, "A imagem deve ser JPEG ou WEBP.")
		return
	}
	var n int
	if err := a.db.QueryRow(ctx, `SELECT count(*) FROM trip_place_images i JOIN trip_places p ON p.id = i.place_id
		WHERE p.id = $1 AND p.album_id = $2`, pid, al.ID).Scan(&n); err != nil {
		a.serverError(w, r, err)
		return
	}
	var exists bool
	if err := a.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM trip_places WHERE id = $1 AND album_id = $2)`, pid, al.ID).Scan(&exists); err != nil {
		a.serverError(w, r, err)
		return
	}
	if !exists {
		writeError(w, 404, "Lugar não encontrado.")
		return
	}
	if n >= maxPlaceImages {
		writeError(w, 400, "Um lugar tem no máximo 12 imagens.")
		return
	}
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxPlaceImageBytes+1))
	if err != nil || len(data) == 0 || len(data) > maxPlaceImageBytes {
		writeError(w, 400, "A imagem pode ter até 4 MB.")
		return
	}
	if err := a.savePlaceImage(ctx, al.ID, pid, data, ctype); err != nil {
		a.serverError(w, r, err)
		return
	}
	a.writePlace(w, r, al.ID, pid, 201)
}

// placeImageExt: the picture types a place takes, and their file extension in the bucket.
var placeImageExt = map[string]string{"image/jpeg": "jpg", "image/webp": "webp"}

// savePlaceImage stores one picture of a place (ctype is a key of placeImageExt) and records it.
func (a *App) savePlaceImage(ctx context.Context, albumID, placeID string, data []byte, ctype string) error {
	var id string
	if err := a.db.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&id); err != nil {
		return err
	}
	key := fmt.Sprintf("places/%s/%s/%s.%s", albumID, placeID, id, placeImageExt[ctype])
	if err := a.store.PutBytes(ctx, key, data, ctype); err != nil {
		return err
	}
	_, err := a.db.Exec(ctx, `INSERT INTO trip_place_images (id, place_id, key) VALUES ($1, $2, $3)`, id, placeID, key)
	return err
}

// DELETE /albums/{id}/roteiro/places/{placeId}/images/{imageId} → 204.
func (a *App) handleDeletePlaceImage(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	pid, ok := pathID(w, r, "placeId")
	if !ok {
		return
	}
	iid, ok := pathID(w, r, "imageId")
	if !ok {
		return
	}
	var key string
	err := a.db.QueryRow(r.Context(), `DELETE FROM trip_place_images i USING trip_places p
		WHERE i.place_id = p.id AND p.id = $1 AND p.album_id = $2 AND i.id = $3 RETURNING i.key`, pid, al.ID, iid).Scan(&key)
	if isNoRows(err) {
		writeError(w, 404, "Imagem não encontrada.")
		return
	}
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	a.removeKeys(r.Context(), []string{key})
	w.WriteHeader(204)
}

// placeImageKeys are the bucket files of a place's pictures (or of every place of an album).
func (a *App) placeImageKeys(ctx context.Context, albumID, placeID string) []string {
	rows, err := a.db.Query(ctx, `SELECT i.key FROM trip_place_images i JOIN trip_places p ON p.id = i.place_id
		WHERE p.album_id = $1 AND ($2 = '' OR p.id::text = $2)`, albumID, placeID)
	if err != nil {
		return nil
	}
	keys, _ := pgx.CollectRows(rows, pgx.RowTo[string])
	return keys
}

// removeKeys deletes files from the bucket; a failure only leaves garbage, so it's logged.
func (a *App) removeKeys(ctx context.Context, keys []string) {
	if len(keys) == 0 {
		return
	}
	if err := a.store.Remove(ctx, keys); err != nil {
		a.log.Warn("remove files", "n", len(keys), "err", err)
	}
}
