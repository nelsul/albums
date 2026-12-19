package main

import (
	"context"
	"strings"
	"testing"
)

// fakePlaces stands in for Photon and Google's redirects.
type fakePlaces struct{}

func (fakePlaces) Search(_ context.Context, q string, _, _ float64) ([]PlaceResult, error) {
	return []PlaceResult{{Name: "Mercado Público", Detail: "Centro · Florianópolis", Lat: -27.5969, Lng: -48.5536}}, nil
}

func (fakePlaces) Reverse(context.Context, float64, float64) (string, error) {
	return "Rua das Rendeiras · Lagoa da Conceição", nil
}

func (fakePlaces) Follow(_ context.Context, link string) (string, error) {
	if link == "https://maps.app.goo.gl/abc" {
		return "https://www.google.com/maps/place/Mercado+P%C3%BAblico/@-27.59,-48.55,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d-27.5969!4d-48.5536", nil
	}
	return "https://www.google.com/maps?cid=123", nil
}

func TestParseMapsURL(t *testing.T) {
	cases := []struct {
		url      string
		name     string
		lat, lng float64
		ok       bool
	}{
		{"https://www.google.com/maps/place/Praia+da+Joaquina/@-27.62,-48.45,15z/data=!4m6!3m5!8m2!3d-27.6290!4d-48.4490", "Praia da Joaquina", -27.629, -48.449, true},
		{"https://www.google.com/maps/@-27.6,-48.5,14z", "", -27.6, -48.5, true},
		{"https://maps.google.com/?q=-27.5,-48.6", "", -27.5, -48.6, true},
		{"https://www.google.com/maps/search/?api=1&query=Ostradamus", "Ostradamus", 0, 0, false},
		{"https://www.google.com/maps?cid=123", "", 0, 0, false},
	}
	for _, c := range cases {
		name, lat, lng, ok := parseMapsURL(c.url)
		if name != c.name || ok != c.ok || (ok && (lat != c.lat || lng != c.lng)) {
			t.Errorf("%s → %q %v %v %v", c.url, name, lat, lng, ok)
		}
	}
	for _, bad := range []string{"http://maps.app.goo.gl/x", "https://evil.example/maps", "https://maps.app.goo.gl:8443/x", "https://localhost/x"} {
		if isGoogleMapsURL(bad) {
			t.Errorf("accepted %s", bad)
		}
	}
}

func TestPlaceSearchAndLinks(t *testing.T) {
	ta := newTestApp(t, "ana")
	ana := ta.as("ana")
	var found []PlaceResult
	if code := ana.do("GET", "/api/places?q=mercado&lat=-27.6&lng=-48.5", nil, &found); code != 200 || len(found) != 1 {
		t.Fatalf("search: %d %+v", code, found)
	}
	if code := ana.do("GET", "/api/places?q=m", nil, nil); code != 400 {
		t.Fatalf("short query: %d", code)
	}

	var p PlaceResult
	if code := ana.do("POST", "/api/places/from-link", map[string]any{"url": "Mercado Público\nhttps://maps.app.goo.gl/abc"}, &p); code != 200 ||
		p.Name != "Mercado Público" || p.Lat != -27.5969 || p.Detail == "" || p.Link != "https://maps.app.goo.gl/abc" {
		t.Fatalf("short link: %d %+v", code, p)
	}
	if code := ana.do("POST", "/api/places/from-link", map[string]any{"url": "https://maps.app.goo.gl/nothing"}, nil); code != 422 {
		t.Fatalf("link without a place: %d", code)
	}
	if code := ana.do("POST", "/api/places/from-link", map[string]any{"url": "https://evil.example/maps/place/x"}, nil); code != 400 {
		t.Fatalf("other host: %d", code)
	}
}

func TestRoteiro(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla")
	al := newSharedAlbum(t, ta) // ana owns it, bruno is in
	ana, bruno, carla := ta.as("ana"), ta.as("bruno"), ta.as("carla")
	rt := al + "/roteiro"

	var empty Roteiro
	if code := bruno.do("GET", rt, nil, &empty); code != 200 || len(empty.Places) != 0 || empty.Stops == nil {
		t.Fatalf("empty roteiro: %d %+v", code, empty)
	}
	if code := carla.do("GET", rt, nil, nil); code != 404 {
		t.Fatalf("outsider reads: %d", code)
	}

	// Only the owner adds places.
	place := map[string]any{"name": " Praia da Joaquina ", "category": "passeio", "lat": -27.629, "lng": -48.449, "link": "https://maps.app.goo.gl/abc"}
	if code := bruno.do("POST", rt+"/places", place, nil); code != 403 {
		t.Fatalf("member adds place: %d", code)
	}
	var joaquina TripPlace
	if code := ana.do("POST", rt+"/places", place, &joaquina); code != 201 || joaquina.Name != "Praia da Joaquina" {
		t.Fatalf("owner adds place: %d %+v", code, joaquina)
	}
	if code := ana.do("POST", rt+"/places", map[string]any{"name": "X", "lat": 99, "lng": 0}, nil); code != 400 {
		t.Fatalf("bad position: %d", code)
	}
	var edited TripPlace
	if code := ana.do("PATCH", rt+"/places/"+joaquina.ID, map[string]any{"note": "Levar protetor"}, &edited); code != 200 || edited.Note != "Levar protetor" || edited.Name != "Praia da Joaquina" {
		t.Fatalf("edit place: %d %+v", code, edited)
	}

	// A photo taken there shows up by itself; another is added by hand by bruno.
	md := upload(t, ta, "bruno", al, 1000, nil)
	ta.db.Exec(context.Background(), `UPDATE media SET lat = -27.6291, lng = -48.4491 WHERE id = $1`, md.ID)
	far := upload(t, ta, "bruno", al, 1000, nil)
	if code := bruno.do("POST", rt+"/places/"+joaquina.ID+"/photos", map[string]any{"media_id": far.ID}, nil); code != 204 {
		t.Fatalf("bruno adds a photo: %d", code)
	}
	var got Roteiro
	ana.do("GET", rt, nil, &got)
	if len(got.Places) != 1 || len(got.Places[0].Photos) != 2 || got.Places[0].Photos[0] != far.ID || got.Places[0].Photos[1] != md.ID {
		t.Fatalf("place photos: %+v", got.Places)
	}

	// A day: two stops, then the same day again keeps "Fomos!".
	day := rt + "/days/2026-11-16"
	stops := map[string]any{"stops": []map[string]any{
		{"time": "9h", "place_id": joaquina.ID, "transport": "carro"},
		{"time": "20h", "label": "Jantar em casa"},
	}}
	if code := bruno.do("PUT", day, stops, nil); code != 403 {
		t.Fatalf("member edits day: %d", code)
	}
	if code := ana.do("PUT", day, stops, &got); code != 200 || len(got.Stops) != 2 || got.Stops[0].Day != "2026-11-16" || *got.Stops[0].PlaceID != joaquina.ID {
		t.Fatalf("put day: %d %+v", code, got.Stops)
	}
	first := got.Stops[0].ID
	if code := bruno.do("POST", rt+"/stops/"+first+"/visited", map[string]any{"visited": true}, nil); code != 403 {
		t.Fatalf("member ticks: %d", code)
	}
	if code := ana.do("POST", rt+"/stops/"+first+"/visited", map[string]any{"visited": true}, nil); code != 200 {
		t.Fatalf("owner ticks: %d", code)
	}
	again := map[string]any{"stops": []map[string]any{
		{"time": "8h", "label": "Café"},
		{"id": first, "time": "9h30", "place_id": joaquina.ID},
	}}
	ana.do("PUT", day, again, &got)
	if len(got.Stops) != 2 || got.Stops[0].VisitedAt != nil || got.Stops[1].VisitedAt == nil || got.Stops[1].Time != "9h30" {
		t.Fatalf("visited kept: %+v", got.Stops)
	}
	if code := ana.do("PUT", day, map[string]any{"stops": []map[string]any{{"time": "9h"}}}, nil); code != 400 {
		t.Fatalf("stop without place or label: %d", code)
	}

	// Deleting a place keeps its stops, named.
	if code := ana.do("DELETE", rt+"/places/"+joaquina.ID, nil, nil); code != 204 {
		t.Fatalf("delete place: %d", code)
	}
	ana.do("GET", rt, nil, &got)
	if got.Stops[1].PlaceID != nil || got.Stops[1].Label != "Praia da Joaquina" {
		t.Fatalf("stop after place deleted: %+v", got.Stops[1])
	}

	// Stays: an Airbnb for ana and bruno; carla isn't in the album, so she's left out.
	var members []Member
	ana.do("GET", al+"/members", nil, &members)
	ids := []string{}
	for _, m := range members {
		ids = append(ids, m.ID)
	}
	var me Person
	carla.do("GET", "/api/me", nil, &me)
	ids = append(ids, me.ID)
	stay := map[string]any{"kind": "airbnb", "name": "Airbnb da Lagoa", "lat": -27.6, "lng": -48.47, "check_in": "2026-11-11", "check_out": "2026-11-18", "guests": ids}
	if code := bruno.do("POST", rt+"/stays", stay, nil); code != 403 {
		t.Fatalf("member adds stay: %d", code)
	}
	var s TripStay
	if code := ana.do("POST", rt+"/stays", stay, &s); code != 201 || len(s.Guests) != 2 || *s.CheckIn != "2026-11-11" {
		t.Fatalf("add stay: %d %+v", code, s)
	}
	if code := ana.do("PATCH", rt+"/stays/"+s.ID, map[string]any{"check_out": "", "guests": ids[:1]}, &s); code != 200 || s.CheckOut != nil || len(s.Guests) != 1 {
		t.Fatalf("edit stay: %d %+v", code, s)
	}
	if code := ana.do("POST", rt+"/stays", map[string]any{"kind": "tenda", "name": "x", "lat": 0, "lng": 0}, nil); code != 400 {
		t.Fatalf("bad kind: %d", code)
	}
	if code := ana.do("DELETE", rt+"/stays/"+s.ID, nil, nil); code != 204 {
		t.Fatalf("delete stay: %d", code)
	}
}

// A stop moves to another day when that day is sent with its id: it leaves the first day, keeps its id
// and its "Fomos!", and the place stays the trip's.
func TestRoteiroMoveStop(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	al := newSharedAlbum(t, ta)
	ana := ta.as("ana")
	rt := al + "/roteiro"
	var mercado, ponte TripPlace
	ana.do("POST", rt+"/places", map[string]any{"name": "Mercado Público", "lat": -27.597, "lng": -48.554}, &mercado)
	ana.do("POST", rt+"/places", map[string]any{"name": "Ponte Hercílio Luz", "lat": -27.594, "lng": -48.566}, &ponte)
	d1, d2 := rt+"/days/2026-11-16", rt+"/days/2026-11-17"

	var got Roteiro
	ana.do("PUT", d1, map[string]any{"stops": []map[string]any{
		{"time": "9h", "place_id": mercado.ID, "transport": "a pé", "note": "Pastel"},
		{"time": "17h", "place_id": ponte.ID},
	}}, &got)
	ana.do("PUT", d2, map[string]any{"stops": []map[string]any{{"time": "10h", "label": "Praia"}}}, &got)
	if len(got.Stops) != 3 {
		t.Fatalf("setup: %+v", got.Stops)
	}
	mercadoStop := got.Stops[0]
	if code := ana.do("POST", rt+"/stops/"+mercadoStop.ID+"/visited", map[string]any{"visited": true}, nil); code != 200 {
		t.Fatalf("tick: %d", code)
	}

	// Mercado goes to the 17th, before the beach.
	if code := ana.do("PUT", d2, map[string]any{"stops": []map[string]any{
		{"id": mercadoStop.ID, "time": "9h", "place_id": mercado.ID, "transport": "a pé", "note": "Pastel"},
		{"id": got.Stops[2].ID, "time": "10h", "label": "Praia"},
	}}, &got); code != 200 {
		t.Fatalf("move: %d", code)
	}
	if len(got.Stops) != 3 {
		t.Fatalf("a stop was copied or lost: %+v", got.Stops)
	}
	first, moved := got.Stops[0], got.Stops[1]
	if first.Day != "2026-11-16" || *first.PlaceID != ponte.ID {
		t.Fatalf("the 16th keeps the bridge only: %+v", got.Stops)
	}
	if moved.Day != "2026-11-17" || moved.ID != mercadoStop.ID || moved.VisitedAt == nil || moved.Note != "Pastel" || got.Stops[2].Label != "Praia" {
		t.Fatalf("moved stop: %+v", got.Stops)
	}

	// The same id twice is the stop and a copy of it, not an error.
	if code := ana.do("PUT", d2, map[string]any{"stops": []map[string]any{
		{"id": moved.ID, "place_id": mercado.ID}, {"id": moved.ID, "place_id": mercado.ID},
	}}, &got); code != 200 || len(got.Stops) != 3 || got.Stops[1].ID != moved.ID || got.Stops[2].ID == moved.ID || got.Stops[2].VisitedAt != nil {
		t.Fatalf("same id twice: %d %+v", code, got.Stops)
	}
	if code := ana.do("PUT", d2, map[string]any{"stops": []map[string]any{{"id": "x", "label": "Praia"}}}, nil); code != 400 {
		t.Fatalf("bad stop id: %d", code)
	}

	// Another album's stop doesn't move: it's a new stop here.
	other := newSharedAlbum(t, ta)
	ana.do("PUT", other+"/roteiro/days/2026-11-16", map[string]any{"stops": []map[string]any{{"label": "Lá"}}}, &got)
	theirs := got.Stops[0].ID
	ana.do("PUT", d1, map[string]any{"stops": []map[string]any{{"id": theirs, "label": "Lá"}}}, &got)
	var still Roteiro
	ana.do("GET", other+"/roteiro", nil, &still)
	if len(still.Stops) != 1 || still.Stops[0].ID != theirs {
		t.Fatalf("other album's stop moved: %+v", still.Stops)
	}
}

func TestPlaceImages(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	al := newSharedAlbum(t, ta)
	ana, bruno := ta.as("ana"), ta.as("bruno")
	rt := al + "/roteiro"
	var p TripPlace
	ana.do("POST", rt+"/places", map[string]any{"name": "Ópera de Arame", "lat": -25.38, "lng": -49.27}, &p)
	path := rt + "/places/" + p.ID + "/images"

	if code := bruno.raw("POST", path, "image/jpeg", []byte("jpeg")); code != 403 {
		t.Fatalf("member adds image: %d", code)
	}
	if code := ana.raw("POST", path, "image/png", []byte("png")); code != 400 {
		t.Fatalf("png: %d", code)
	}
	if code := ana.raw("POST", path, "image/jpeg", []byte("jpeg")); code != 201 {
		t.Fatalf("add image: %d", code)
	}
	var got Roteiro
	bruno.do("GET", rt, nil, &got)
	if len(got.Places) != 1 || len(got.Places[0].Images) != 1 || got.Places[0].Images[0].URL == "" {
		t.Fatalf("images: %+v", got.Places)
	}
	img := got.Places[0].Images[0]
	key := strings.TrimSuffix(strings.TrimPrefix(img.URL, "https://bucket.test/"), "?signed")
	if !ta.store.has(key) {
		t.Fatalf("file not stored: %s", key)
	}
	if code := bruno.do("DELETE", path+"/"+img.ID, nil, nil); code != 403 {
		t.Fatalf("member deletes image: %d", code)
	}
	if code := ana.do("DELETE", path+"/"+img.ID, nil, nil); code != 204 || ta.store.has(key) {
		t.Fatalf("delete image: %d", code)
	}
	// Deleting the place takes its pictures with it.
	ana.raw("POST", path, "image/webp", []byte("webp"))
	bruno.do("GET", rt, nil, &got)
	key = strings.TrimSuffix(strings.TrimPrefix(got.Places[0].Images[0].URL, "https://bucket.test/"), "?signed")
	if code := ana.do("DELETE", rt+"/places/"+p.ID, nil, nil); code != 204 || ta.store.has(key) {
		t.Fatalf("place deleted, image kept: %d", code)
	}
}

// A trip turned into another kind of album and back keeps everything: its dates, its places, the
// stops of its days and where people sleep. The kind is only how the album looks.
func TestChangingTheKindKeepsTheRoteiro(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	al := newSharedAlbum(t, ta)
	ana := ta.as("ana")
	rt := al + "/roteiro"

	var album Album
	if code := ana.do("PATCH", al, map[string]any{"kind": "trip", "title": "Praia", "place": "Floripa", "starts_on": "2026-11-16", "ends_on": "2026-11-20"}, &album); code != 200 {
		t.Fatalf("dates: %d", code)
	}
	var mercado TripPlace
	if code := ana.do("POST", rt+"/places", map[string]any{"name": "Mercado Público", "lat": -27.597, "lng": -48.554}, &mercado); code != 201 {
		t.Fatalf("place: %d", code)
	}
	var before Roteiro
	if code := ana.do("PUT", rt+"/days/2026-11-17", map[string]any{"stops": []map[string]any{{"time": "9h", "place_id": mercado.ID, "note": "Pastel"}}}, &before); code != 200 || len(before.Stops) != 1 {
		t.Fatalf("day: %d %+v", code, before)
	}
	if code := ana.do("POST", rt+"/stays", map[string]any{"kind": "hotel", "name": "Pousada", "lat": -27.6, "lng": -48.5, "check_in": "2026-11-16", "check_out": "2026-11-20"}, nil); code != 201 {
		t.Fatalf("stay: %d", code)
	}

	// A night out now, as the apps send it: the kind with everything else as it was.
	if code := ana.do("PATCH", al, map[string]any{"kind": "night_out", "title": "Praia", "place": "Floripa", "starts_on": "2026-11-16", "ends_on": "2026-11-20"}, &album); code != 200 || album.Kind != "night_out" {
		t.Fatalf("to night out: %d %+v", code, album)
	}
	// And a trip again.
	if code := ana.do("PATCH", al, map[string]any{"kind": "trip"}, &album); code != 200 || album.Kind != "trip" {
		t.Fatalf("back to trip: %d %+v", code, album)
	}
	if album.StartsOn == nil || *album.StartsOn != "2026-11-16" || album.EndsOn == nil || *album.EndsOn != "2026-11-20" || album.Place != "Floripa" {
		t.Fatalf("dates and place after the round trip: %+v", album)
	}
	var after Roteiro
	if code := ana.do("GET", rt, nil, &after); code != 200 {
		t.Fatalf("roteiro: %d", code)
	}
	if len(after.Places) != 1 || after.Places[0].ID != mercado.ID || len(after.Stops) != 1 || after.Stops[0].Note != "Pastel" || len(after.Stays) != 1 || after.Stays[0].Name != "Pousada" {
		t.Fatalf("roteiro after the round trip: %+v", after)
	}
}

// Deleting an album takes everything of it, for everyone: only its owner can.
func TestDeletingAnAlbumTakesItsRoteiroAndPhotos(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	al := newSharedAlbum(t, ta)
	ana, bruno := ta.as("ana"), ta.as("bruno")
	m := upload(t, ta, "bruno", al, 1024, nil)
	if code := ana.do("POST", al+"/roteiro/places", map[string]any{"name": "Mercado Público", "lat": -27.597, "lng": -48.554}, nil); code != 201 {
		t.Fatalf("place: %d", code)
	}
	if code := bruno.do("DELETE", al, nil, nil); code != 403 {
		t.Fatalf("a member deletes: %d", code)
	}
	if code := ana.do("DELETE", al, nil, nil); code != 204 {
		t.Fatalf("the owner deletes: %d", code)
	}
	for _, path := range []string{al, al + "/roteiro", al + "/media", "/api/media/" + m.ID} {
		if code := bruno.do("GET", path, nil, nil); code != 404 {
			t.Fatalf("%s after the deletion: %d", path, code)
		}
	}
	var feed struct {
		Items []Media `json:"items"`
	}
	if code := bruno.do("GET", "/api/feed", nil, &feed); code != 200 || len(feed.Items) != 0 {
		t.Fatalf("the home feed after the deletion: %d %+v", code, feed)
	}
}
