package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
)

// import-places adds places, with their pictures, to a trip's roteiro from a JSON file, the way its
// owner would in the apps (the same checks, the same bucket files). It's for places researched for
// someone else's trip:
//
//	{"album_id": "…", "places": [{"name": "…", "category": "passeio", "address": "…",
//	  "lat": -9.665, "lng": -35.7035, "hours": "…", "note": "…", "link": "https://…",
//	  "images": ["orla-1.jpg", "orla-2.jpg"]}]}
//
// Images are JPEG or WEBP files (up to 4 MB, 12 per place) in the JSON file's folder, added in
// the order listed. Every place and picture is checked before anything is added. Without
// IMPORT_APPLY=true it only checks and counts. A place whose name the album already has is
// skipped, so running it again adds only what's missing. It runs on the server (AGENTS.md).

type placesFile struct {
	AlbumID string        `json:"album_id"`
	Places  []importPlace `json:"places"`
}

type importPlace struct {
	placeIn
	Images []string `json:"images"`
}

type placeImageFile struct {
	name  string
	data  []byte
	ctype string
}

type placesReport struct {
	Added, Skipped, Images int
}

func (a *App) importPlaces(ctx context.Context, f placesFile, dir string, apply bool) (placesReport, error) {
	var rep placesReport
	var exists bool
	if err := a.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM albums WHERE id::text = $1)`, f.AlbumID).Scan(&exists); err != nil {
		return rep, err
	}
	if !exists {
		return rep, fmt.Errorf("album %q not found", f.AlbumID)
	}
	have, err := a.placeNames(ctx, f.AlbumID)
	if err != nil {
		return rep, err
	}

	images := make([][]placeImageFile, len(f.Places))
	inFile := map[string]bool{}
	for i := range f.Places {
		p := &f.Places[i]
		if msg := p.validate(true); msg != "" {
			return rep, fmt.Errorf("place %d: %s", i+1, msg)
		}
		if msg := p.lengthsOK(); msg != "" {
			return rep, fmt.Errorf("%s: %s", *p.Name, msg)
		}
		key := strings.ToLower(*p.Name)
		if inFile[key] {
			return rep, fmt.Errorf("%s is in the file twice", *p.Name)
		}
		inFile[key] = true
		if len(p.Images) > maxPlaceImages {
			return rep, fmt.Errorf("%s: %d images, at most %d", *p.Name, len(p.Images), maxPlaceImages)
		}
		for _, name := range p.Images {
			img, err := readPlaceImage(dir, name)
			if err != nil {
				return rep, fmt.Errorf("%s: %w", *p.Name, err)
			}
			images[i] = append(images[i], img)
		}
	}

	for i, p := range f.Places {
		if have[strings.ToLower(*p.Name)] {
			rep.Skipped++
			a.log.Info("places import: already in the album, skipped", "place", *p.Name)
			continue
		}
		rep.Added++
		rep.Images += len(images[i])
		if !apply {
			a.log.Info("places import: would add", "place", *p.Name, "images", len(images[i]))
			continue
		}
		id, err := a.insertPlace(ctx, f.AlbumID, p.placeIn)
		if err != nil {
			return rep, fmt.Errorf("%s: %w", *p.Name, err)
		}
		for _, img := range images[i] {
			if err := a.savePlaceImage(ctx, f.AlbumID, id, img.data, img.ctype); err != nil {
				return rep, fmt.Errorf("%s, image %s: %w", *p.Name, img.name, err)
			}
		}
		a.log.Info("places import: added", "place", *p.Name, "id", id, "images", len(images[i]))
	}
	return rep, nil
}

// placeNames are the album's place names, lowercased.
func (a *App) placeNames(ctx context.Context, albumID string) (map[string]bool, error) {
	rows, err := a.db.Query(ctx, `SELECT name FROM trip_places WHERE album_id::text = $1`, albumID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	names := map[string]bool{}
	for rows.Next() {
		var n string
		if err := rows.Scan(&n); err != nil {
			return nil, err
		}
		names[strings.ToLower(n)] = true
	}
	return names, rows.Err()
}

// lengthsOK checks the columns' limits (migration 008), which the API leaves to the database.
func (in *placeIn) lengthsOK() string {
	for _, f := range []struct {
		v   *string
		max int
		msg string
	}{{in.Address, 300, "address"}, {in.Hours, 300, "hours"}, {in.Note, 2000, "note"}, {in.Link, 2000, "link"}} {
		if f.v != nil && len([]rune(strings.TrimSpace(*f.v))) > f.max {
			return fmt.Sprintf("%s is longer than %d characters", f.msg, f.max)
		}
	}
	return ""
}

// readPlaceImage reads one picture from the JSON file's folder.
func readPlaceImage(dir, name string) (placeImageFile, error) {
	if name == "" || filepath.Base(name) != name {
		return placeImageFile{}, fmt.Errorf("image %q: give a file name in the JSON file's folder", name)
	}
	data, err := os.ReadFile(filepath.Join(dir, name))
	if err != nil {
		return placeImageFile{}, err
	}
	if len(data) == 0 || len(data) > maxPlaceImageBytes {
		return placeImageFile{}, fmt.Errorf("image %s: %d bytes, at most 4 MB", name, len(data))
	}
	ctype := http.DetectContentType(data)
	if placeImageExt[ctype] == "" {
		return placeImageFile{}, fmt.Errorf("image %s is %s, not JPEG or WEBP", name, ctype)
	}
	return placeImageFile{name: name, data: data, ctype: ctype}, nil
}

func readPlacesFile(path string) (placesFile, error) {
	var f placesFile
	raw, err := os.ReadFile(path)
	if err != nil {
		return f, err
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&f); err != nil {
		return f, fmt.Errorf("read %s: %w", path, err)
	}
	return f, nil
}

func runImportPlaces(log *slog.Logger) error {
	cfg, err := loadConfig()
	if err != nil {
		return err
	}
	path := os.Getenv("PLACES_FILE")
	if path == "" {
		return errors.New("PLACES_FILE is required")
	}
	apply := os.Getenv("IMPORT_APPLY") == "true"
	f, err := readPlacesFile(path)
	if err != nil {
		return err
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	db, err := connectDB(ctx, cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer db.Close()
	store, err := newS3Store(ctx, cfg)
	if err != nil {
		return err
	}
	app := &App{cfg: cfg, db: db, store: store, log: log}
	rep, err := app.importPlaces(ctx, f, filepath.Dir(path), apply)
	log.Info("places import", "apply", apply, "added", rep.Added, "skipped", rep.Skipped, "images", rep.Images)
	return err
}
