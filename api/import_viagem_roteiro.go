package main

import (
	"context"
	"crypto/sha1"
	"fmt"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// Viagem's itinerary, as viagem/export.sql exports it (curitiba-trip's places, itinerary_days,
// itinerary_stops, stays and stay_guests).
type viagemRoteiro struct {
	Places []struct {
		ID       string  `json:"id"` // a slug ("jardim-botanico") or random text
		Name     string  `json:"name"`
		Category string  `json:"category"`
		Lat      float64 `json:"lat"`
		Lng      float64 `json:"lng"`
		Address  string  `json:"address"`
		Hours    string  `json:"hours"`
		Price    string  `json:"price"`
		Desc     string  `json:"description"`
		Link     string  `json:"link"`
	} `json:"places"`
	Days []struct {
		Date  string `json:"date"`
		Title string `json:"title"`
		Lead  string `json:"lead"`
	} `json:"days"`
	Stops []struct {
		ID        string     `json:"id"`
		Day       string     `json:"day"`
		Position  int        `json:"position"`
		Time      string     `json:"time"`
		PlaceID   *string    `json:"place_id"`
		Label     string     `json:"label"`
		Transport string     `json:"transport"`
		Note      string     `json:"note"`
		VisitedAt *time.Time `json:"visited_at"`
		VisitedBy *string    `json:"visited_by"`
	} `json:"stops"`
	Stays []struct {
		ID       string  `json:"id"`
		Name     string  `json:"name"`
		Kind     string  `json:"kind"`
		Lat      float64 `json:"lat"`
		Lng      float64 `json:"lng"`
		Address  string  `json:"address"`
		Link     string  `json:"link"`
		CheckIn  *string `json:"check_in"`
		CheckOut *string `json:"check_out"`
	} `json:"stays"`
	StayGuests []struct {
		StayID string `json:"stay_id"`
		UserID string `json:"user_id"`
	} `json:"stay_guests"`
}

// Viagem's transports, as the Albums apps write them.
var viagemTransport = map[string]string{"onibus": "ônibus", "turismo": "Linha Turismo", "uber": "uber", "pe": "a pé", "rodo": "rodoviária"}

// placeUUID gives Viagem's text place ids a stable uuid, so running the import again finds them.
func placeUUID(id string) string {
	h := sha1.Sum([]byte("viagem-place:" + id))
	h[6] = h[6]&0x0f | 0x50 // version 5
	h[8] = h[8]&0x3f | 0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", h[0:4], h[4:6], h[6:8], h[8:10], h[10:16])
}

func cut(s string, n int) string {
	s = strings.TrimSpace(s)
	if r := []rune(s); len(r) > n {
		return string(r[:n-1]) + "…"
	}
	return s
}

func countRoteiro(r viagemRoteiro, account map[string]Account, rep *importReport) {
	rep.Places, rep.Stops, rep.Stays = len(r.Places), len(r.Stops), len(r.Stays)
	for _, d := range r.Days {
		if strings.TrimSpace(d.Title) != "" || strings.TrimSpace(d.Lead) != "" {
			rep.Days++
		}
	}
	for _, g := range r.StayGuests {
		if account[g.UserID].ID != "" {
			rep.Guests++
		}
	}
}

// importRoteiro adds Viagem's itinerary to the album, keeping Viagem's ids: what's already there is
// left as it is, so running it again changes nothing and never overwrites edits made in Albums.
func (a *App) importRoteiro(ctx context.Context, r viagemRoteiro, userID map[string]string) error {
	return pgx.BeginFunc(ctx, a.db, func(tx pgx.Tx) error {
		for _, p := range r.Places {
			cat := p.Category
			if cat != "comer" && cat != "passeio" {
				cat = "outro"
			}
			note := strings.TrimSpace(p.Desc)
			if price := strings.TrimSpace(p.Price); price != "" {
				note = strings.TrimSpace(note + "\n" + price)
			}
			link := strings.TrimSpace(p.Link)
			if !strings.HasPrefix(link, "https://") {
				link = ""
			}
			if _, err := tx.Exec(ctx, `INSERT INTO trip_places (id, album_id, name, category, address, lat, lng, hours, note, link)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) ON CONFLICT (id) DO NOTHING`,
				placeUUID(p.ID), viagemAlbumID, cut(p.Name, 120), cat, cut(p.Address, 300), p.Lat, p.Lng, cut(p.Hours, 300), cut(note, 2000), cut(link, 2000)); err != nil {
				return fmt.Errorf("place %s: %w", p.ID, err)
			}
		}
		for _, d := range r.Days {
			if strings.TrimSpace(d.Title) == "" && strings.TrimSpace(d.Lead) == "" {
				continue
			}
			if _, err := tx.Exec(ctx, `INSERT INTO trip_days (album_id, day, title, note) VALUES ($1, $2, $3, $4) ON CONFLICT DO NOTHING`,
				viagemAlbumID, d.Date, cut(d.Title, 120), cut(d.Lead, 2000)); err != nil {
				return fmt.Errorf("day %s: %w", d.Date, err)
			}
		}
		for _, s := range r.Stops {
			var place *string
			if s.PlaceID != nil && *s.PlaceID != "" {
				id := placeUUID(*s.PlaceID)
				place = &id
			}
			var by *string
			if s.VisitedBy != nil && userID[*s.VisitedBy] != "" {
				id := userID[*s.VisitedBy]
				by = &id
			}
			label := cut(s.Label, 120)
			if place == nil && label == "" {
				label = "Parada"
			}
			if _, err := tx.Exec(ctx, `INSERT INTO trip_stops (id, album_id, day, position, time, place_id, label, transport, note, visited_at, visited_by)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11) ON CONFLICT (id) DO NOTHING`,
				s.ID, viagemAlbumID, s.Day, s.Position, cut(s.Time, 20), place, label, cut(viagemTransport[s.Transport], 40), cut(s.Note, 1000), s.VisitedAt, by); err != nil {
				return fmt.Errorf("stop %s: %w", s.ID, err)
			}
		}
		for _, s := range r.Stays {
			kind := s.Kind
			if kind != "casa" && kind != "hotel" && kind != "airbnb" {
				kind = "hotel"
			}
			link := strings.TrimSpace(s.Link)
			if !strings.HasPrefix(link, "https://") {
				link = ""
			}
			if _, err := tx.Exec(ctx, `INSERT INTO trip_stays (id, album_id, kind, name, address, lat, lng, link, check_in, check_out)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) ON CONFLICT (id) DO NOTHING`,
				s.ID, viagemAlbumID, kind, cut(s.Name, 120), cut(s.Address, 300), s.Lat, s.Lng, cut(link, 2000), s.CheckIn, s.CheckOut); err != nil {
				return fmt.Errorf("stay %s: %w", s.ID, err)
			}
		}
		for _, g := range r.StayGuests {
			if userID[g.UserID] == "" {
				continue
			}
			if _, err := tx.Exec(ctx, `INSERT INTO trip_stay_guests (stay_id, user_id)
				SELECT $1, $2 WHERE EXISTS (SELECT 1 FROM trip_stays WHERE id = $1 AND album_id = $3) ON CONFLICT DO NOTHING`,
				g.StayID, userID[g.UserID], viagemAlbumID); err != nil {
				return fmt.Errorf("stay guest: %w", err)
			}
		}
		return nil
	})
}
