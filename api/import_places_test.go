package main

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

var (
	jpegBytes = []byte("\xff\xd8\xff\xe0\x00\x10JFIF\x00fake jpeg")
	webpBytes = []byte("RIFF\x10\x00\x00\x00WEBPVP8 fake webp")
)

func writePlacesDir(t *testing.T, files map[string][]byte) string {
	t.Helper()
	dir := t.TempDir()
	for name, data := range files {
		if err := os.WriteFile(filepath.Join(dir, name), data, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return dir
}

func placesFor(t *testing.T, albumID, js string) placesFile {
	t.Helper()
	path := filepath.Join(t.TempDir(), "places.json")
	if err := os.WriteFile(path, []byte(strings.ReplaceAll(js, "ALBUM", albumID)), 0o644); err != nil {
		t.Fatal(err)
	}
	f, err := readPlacesFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return f
}

func TestImportPlaces(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	al := newSharedAlbum(t, ta)
	albumID := strings.TrimPrefix(al, "/api/albums/")
	ana := ta.as("ana")
	// Ana already has the beach; the import skips it.
	ana.do("POST", al+"/roteiro/places", map[string]any{"name": "Praia do Gunga", "lat": -9.86, "lng": -35.90}, nil)

	dir := writePlacesDir(t, map[string][]byte{"orla-1.jpg": jpegBytes, "orla-2.webp": webpBytes, "gunga.jpg": jpegBytes})
	f := placesFor(t, albumID, `{"album_id": "ALBUM", "places": [
		{"name": " Orla de Pajuçara ", "category": "passeio", "address": "Av. Dr. Antônio Gouveia · Pajuçara", "lat": -9.665, "lng": -35.7035,
		 "hours": "24h", "note": "Calçadão à beira-mar.", "link": "https://www.google.com/maps/search/?api=1&query=Pajucara", "images": ["orla-1.jpg", "orla-2.webp"]},
		{"name": "praia do gunga", "lat": -9.86, "lng": -35.90, "images": ["gunga.jpg"]},
		{"name": "Bodega do Sertão", "category": "comer", "lat": -9.664, "lng": -35.7106}
	]}`)

	// A dry run checks and counts, and adds nothing.
	rep, err := ta.importPlaces(context.Background(), f, dir, false)
	if err != nil || rep != (placesReport{Added: 2, Skipped: 1, Images: 2}) {
		t.Fatalf("dry run: %+v %v", rep, err)
	}
	var got Roteiro
	ana.do("GET", al+"/roteiro", nil, &got)
	if len(got.Places) != 1 {
		t.Fatalf("dry run added places: %d", len(got.Places))
	}

	rep, err = ta.importPlaces(context.Background(), f, dir, true)
	if err != nil || rep != (placesReport{Added: 2, Skipped: 1, Images: 2}) {
		t.Fatalf("apply: %+v %v", rep, err)
	}
	ana.do("GET", al+"/roteiro", nil, &got)
	byName := map[string]TripPlace{}
	for _, p := range got.Places {
		byName[p.Name] = p
	}
	orla, ok := byName["Orla de Pajuçara"]
	if len(got.Places) != 3 || !ok || orla.Category != "passeio" || orla.Hours != "24h" || orla.Note != "Calçadão à beira-mar." || orla.Lat != -9.665 {
		t.Fatalf("places: %+v", got.Places)
	}
	if len(orla.Images) != 2 || !strings.Contains(orla.Images[0].URL, ".jpg") || !strings.Contains(orla.Images[1].URL, ".webp") {
		t.Fatalf("images, in order: %+v", orla.Images)
	}
	for _, img := range orla.Images {
		key := strings.TrimSuffix(strings.TrimPrefix(img.URL, "https://bucket.test/"), "?signed")
		if !strings.HasPrefix(key, "places/"+albumID+"/"+orla.ID+"/") || !ta.store.has(key) {
			t.Fatalf("image not stored like the API stores it: %s", key)
		}
	}
	if b := byName["Bodega do Sertão"]; b.Category != "comer" || len(b.Images) != 0 {
		t.Fatalf("bodega: %+v", b)
	}

	// Running it again adds nothing.
	rep, err = ta.importPlaces(context.Background(), f, dir, true)
	if err != nil || rep != (placesReport{Skipped: 3}) {
		t.Fatalf("again: %+v %v", rep, err)
	}
}

func TestImportPlacesChecksEverythingFirst(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	al := newSharedAlbum(t, ta)
	albumID := strings.TrimPrefix(al, "/api/albums/")
	dir := writePlacesDir(t, map[string][]byte{"ok.jpg": jpegBytes, "pic.png": []byte("\x89PNG\r\n\x1a\nfake png")})
	ok := `{"name": "Marco dos Corais", "lat": -9.6655, "lng": -35.6962, "images": ["ok.jpg"]}`
	cases := map[string]string{
		"bad category":  `{"name": "Ipioca", "category": "praia", "lat": -9.53, "lng": -35.60}`,
		"no position":   `{"name": "Ipioca"}`,
		"http link":     `{"name": "Ipioca", "lat": -9.53, "lng": -35.60, "link": "http://maps.example"}`,
		"long note":     `{"name": "Ipioca", "lat": -9.53, "lng": -35.60, "note": "` + strings.Repeat("a", 2001) + `"}`,
		"png":           `{"name": "Ipioca", "lat": -9.53, "lng": -35.60, "images": ["pic.png"]}`,
		"missing image": `{"name": "Ipioca", "lat": -9.53, "lng": -35.60, "images": ["nope.jpg"]}`,
		"image path":    `{"name": "Ipioca", "lat": -9.53, "lng": -35.60, "images": ["../ok.jpg"]}`,
		"twice":         `{"name": "marco dos corais", "lat": -9.53, "lng": -35.60}`,
	}
	for name, bad := range cases {
		f := placesFor(t, albumID, `{"album_id": "ALBUM", "places": [`+ok+`, `+bad+`]}`)
		if _, err := ta.importPlaces(context.Background(), f, dir, true); err == nil {
			t.Errorf("%s: no error", name)
		}
	}
	var got Roteiro
	ta.as("ana").do("GET", al+"/roteiro", nil, &got)
	if len(got.Places) != 0 {
		t.Fatalf("a bad file added places: %+v", got.Places)
	}

	f := placesFor(t, "00000000-0000-4000-8000-000000000000", `{"album_id": "ALBUM", "places": [`+ok+`]}`)
	if _, err := ta.importPlaces(context.Background(), f, dir, true); err == nil {
		t.Error("unknown album: no error")
	}
	path := filepath.Join(t.TempDir(), "places.json")
	os.WriteFile(path, []byte(`{"album_id": "x", "places": [{"name": "A", "lat": 1, "lng": 1, "photo": "a.jpg"}]}`), 0o644)
	if _, err := readPlacesFile(path); err == nil {
		t.Error("unknown field: no error")
	}
}
