package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// drain runs the media worker until nothing is left to claim now.
func drain(t *testing.T, ta *testApp) {
	t.Helper()
	for {
		j, err := ta.claimProcessing(context.Background(), "")
		if err != nil {
			t.Fatal(err)
		}
		if j == nil {
			return
		}
		ta.processOne(context.Background(), j)
	}
}

func TestProcessingMakesVersions(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	album := newSharedAlbum(t, ta)
	photo := upload(t, ta, "bruno", album, 4000, nil)
	if photo.Processing != "pending" || photo.ThumbURL != "" || photo.URL == "" {
		t.Fatalf("before processing: %+v", photo)
	}
	drain(t, ta)

	var got Media
	if code := ta.as("ana").do("GET", "/api/media/"+photo.ID, nil, &got); code != 200 {
		t.Fatalf("get: %d", code)
	}
	if got.Processing != "done" || got.ThumbURL == "" || got.DisplayURL == "" || got.VideoURL != "" ||
		got.Placeholder == "" || got.Width == nil || *got.Width != 1200 || got.URL == "" {
		t.Fatalf("after processing: %+v", got)
	}
	base := derivedBase(got.AlbumID, got.ID)
	if !ta.store.has(base+"thumb.webp") || !ta.store.has(base+"display.webp") {
		t.Fatalf("versions not stored: %v", ta.store.objects)
	}

	// Videos get a poster and a light MP4, and their duration.
	var st startAnswer
	ta.as("bruno").do("POST", album+"/media", map[string]any{"filename": "VID.MOV", "content_type": "video/quicktime", "size": 9000}, &st)
	ta.store.put(st.Media.objectKeyFromStore(ta), 9000)
	ta.as("bruno").do("POST", "/api/media/"+st.Media.ID+"/complete", map[string]any{"etags": []string{"e"}}, nil)
	drain(t, ta)
	var vid Media
	ta.as("ana").do("GET", "/api/media/"+st.Media.ID, nil, &vid)
	if vid.Processing != "done" || vid.PosterURL == "" || vid.VideoURL == "" || vid.DurationS == nil || *vid.DurationS != 12.5 {
		t.Fatalf("video: %+v", vid)
	}

	// Deleting removes the original and every version.
	if code := ta.as("bruno").do("DELETE", "/api/media/"+photo.ID, nil, nil); code != 204 {
		t.Fatalf("delete: %d", code)
	}
	if ta.store.has(base+"thumb.webp") || ta.store.has(base+"display.webp") {
		t.Fatal("versions left in the bucket")
	}
}

func TestProcessingRetriesThenFails(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	album := newSharedAlbum(t, ta)
	ta.proc.(*fakeProcessor).fail = true
	photo := upload(t, ta, "bruno", album, 4000, nil)
	ctx := context.Background()
	for i := 1; i <= maxProcessAttempts; i++ {
		// Skip the backoff.
		if _, err := ta.db.Exec(ctx, `UPDATE media SET process_after = now()`); err != nil {
			t.Fatal(err)
		}
		drain(t, ta)
	}
	var got Media
	ta.as("ana").do("GET", "/api/media/"+photo.ID, nil, &got)
	if got.Processing != "failed" || ta.proc.(*fakeProcessor).calls != maxProcessAttempts {
		t.Fatalf("after failures: %s, %d calls", got.Processing, ta.proc.(*fakeProcessor).calls)
	}
	// The original is still there: a failed processing loses nothing.
	if got.URL == "" {
		t.Fatal("original gone")
	}
	if _, err := ta.db.Exec(ctx, `UPDATE media SET process_after = now()`); err != nil {
		t.Fatal(err)
	}
	if j, _ := ta.claimProcessing(ctx, ""); j != nil {
		t.Fatal("a failed file was claimed again")
	}
}

func TestPreviewWhileUploading(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	album := newSharedAlbum(t, ta)
	var st startAnswer
	ta.as("bruno").do("POST", album+"/media", map[string]any{"filename": "IMG.HEIC", "content_type": "image/heic", "size": 5000}, &st)
	path := "/api/media/" + st.Media.ID + "/preview"

	put := func(who, ctype string, size int) int {
		req := httptest.NewRequest("PUT", path, strings.NewReader(strings.Repeat("x", size)))
		req.Header.Set("Authorization", "Bearer tok-"+who)
		req.Header.Set("Content-Type", ctype)
		rec := httptest.NewRecorder()
		ta.h.ServeHTTP(rec, req)
		return rec.Code
	}
	if code := put("ana", "image/jpeg", 100); code != 403 {
		t.Fatalf("someone else's preview: %d", code)
	}
	if code := put("bruno", "image/png", 100); code != 400 {
		t.Fatalf("png preview: %d", code)
	}
	if code := put("bruno", "image/jpeg", maxPreviewBytes+1); code != 400 {
		t.Fatalf("big preview: %d", code)
	}
	if code := put("bruno", "image/jpeg", 20000); code != 204 {
		t.Fatalf("preview: %d", code)
	}

	// Others see it in the feed already, as uploading with a preview.
	var f feed
	ta.as("ana").do("GET", album+"/media", nil, &f)
	if len(f.Items) != 1 || f.Items[0].Status != "uploading" || f.Items[0].PreviewURL == "" || f.Items[0].URL != "" {
		t.Fatalf("feed while uploading: %+v", f.Items)
	}

	// When processing is done, the preview goes away.
	previewKey := derivedBase(st.Media.AlbumID, st.Media.ID) + "preview.jpg"
	ta.store.put(st.Media.objectKeyFromStore(ta), 5000)
	ta.as("bruno").do("POST", "/api/media/"+st.Media.ID+"/complete", map[string]any{"etags": []string{"e"}}, nil)
	drain(t, ta)
	var got Media
	ta.as("ana").do("GET", "/api/media/"+st.Media.ID, nil, &got)
	if got.PreviewURL != "" || ta.store.has(previewKey) || got.ThumbURL == "" {
		t.Fatalf("after processing: %+v (preview kept: %v)", got, ta.store.has(previewKey))
	}
	if code := put("bruno", "image/jpeg", 100); code != 204 || ta.store.has(previewKey) {
		t.Fatalf("late preview: %d", code)
	}
}

// TestToolProcessor runs the real libvips and ffmpeg on files in TEST_MEDIA_DIR (skipped without them):
//
//	TEST_MEDIA_DIR=/path/to/photos-and-videos go test -run TestToolProcessor ./...
func TestToolProcessor(t *testing.T) {
	dir := os.Getenv("TEST_MEDIA_DIR")
	if dir == "" || !mediaToolsAvailable() {
		t.Skip("TEST_MEDIA_DIR not set or libvips/ffmpeg missing")
	}
	files, _ := os.ReadDir(dir)
	for _, f := range files {
		name := f.Name()
		ext := strings.ToLower(filepath.Ext(name))
		video := ext == ".mov" || ext == ".mp4"
		t.Run(name, func(t *testing.T) {
			work := t.TempDir()
			var d Derived
			var err error
			if video {
				d, err = toolProcessor{}.Video(context.Background(), filepath.Join(dir, name), work)
			} else {
				d, err = toolProcessor{}.Photo(context.Background(), filepath.Join(dir, name), work)
			}
			if err != nil {
				t.Fatal(err)
			}
			if d.Thumb == "" || d.Placeholder == "" || d.Width == 0 || d.Height == 0 || (video && (d.Video == "" || d.Duration <= 0)) {
				t.Fatalf("derived: %+v", d)
			}
			if len(d.Placeholder) > 2000 {
				t.Fatalf("placeholder too big: %d bytes", len(d.Placeholder))
			}
			gps := "no GPS"
			if d.Lat != nil {
				gps = "GPS"
			}
			t.Logf("%s → %dx%d, placeholder %d B, %s", name, d.Width, d.Height, len(d.Placeholder), gps)
		})
	}
	_ = http.StatusOK
}

func TestCaptureTimes(t *testing.T) {
	got := parseExifTime("2026:11:14 15:43:51", "-03:00")
	if got == nil || got.UTC().Format(time.RFC3339) != "2026-11-14T18:43:51Z" {
		t.Fatalf("with offset: %v", got)
	}
	if parseExifTime("0000:00:00 00:00:00", "") != nil || parseExifTime("", "") != nil || parseExifTime("garbage", "") != nil {
		t.Fatal("bad values should give nil")
	}
	p := probeInfo{}
	p.Format.Tags = map[string]string{"creation_time": "2026-11-15T23:50:17.000000Z", "com.apple.quicktime.creationdate": "2026-11-15T20:50:17-0300"}
	if v := p.taken(); v == nil || v.UTC().Format(time.RFC3339) != "2026-11-15T23:50:17Z" {
		t.Fatalf("video: %v", v)
	}
}

// A photo must not wait behind a slow video: they run in separate lanes.
func TestPhotosDontWaitForVideos(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	album := newSharedAlbum(t, ta)
	gate := make(chan struct{})
	ta.proc.(*fakeProcessor).videoGate = gate
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ta.startWorkers(ctx, 2, 1)

	var st startAnswer
	ta.as("bruno").do("POST", album+"/media", map[string]any{"filename": "VID.MOV", "content_type": "video/quicktime", "size": 9000}, &st)
	ta.store.put(st.Media.objectKeyFromStore(ta), 9000)
	ta.as("bruno").do("POST", "/api/media/"+st.Media.ID+"/complete", map[string]any{"etags": []string{"e"}}, nil)
	photos := []Media{upload(t, ta, "bruno", album, 100, nil), upload(t, ta, "bruno", album, 200, nil), upload(t, ta, "bruno", album, 300, nil)}

	state := func(id string) string {
		var s string
		if err := ta.db.QueryRow(context.Background(), `SELECT processing FROM media WHERE id = $1`, id).Scan(&s); err != nil {
			t.Fatal(err)
		}
		return s
	}
	waitFor := func(id string) {
		deadline := time.Now().Add(5 * time.Second)
		for state(id) != "done" {
			if time.Now().After(deadline) {
				t.Fatalf("%s still %s", id, state(id))
			}
			time.Sleep(20 * time.Millisecond)
		}
	}
	for _, p := range photos {
		waitFor(p.ID)
	}
	if s := state(st.Media.ID); s != "pending" {
		t.Fatalf("video should still be processing, is %s", s)
	}
	close(gate)
	waitFor(st.Media.ID)
}

func TestParseGPS(t *testing.T) {
	for _, tc := range []struct {
		name, json string
		ok         bool
		lat, lng   float64
	}{
		{"photo", `[{"SourceFile":"a.heic","GPSLatitude":-25.4284,"GPSLongitude":-49.2733}]`, true, -25.4284, -49.2733},
		{"video", `[{"SourceFile":"a.mov","GPSCoordinates":"-25.4284 -49.2733 934.2"}]`, true, -25.4284, -49.2733},
		{"none", `[{"SourceFile":"a.jpg"}]`, false, 0, 0},
		{"no fix", `[{"GPSLatitude":0,"GPSLongitude":0}]`, false, 0, 0},
		{"broken", `not json`, false, 0, 0},
	} {
		lat, lng := parseGPS([]byte(tc.json))
		if (lat != nil) != tc.ok || (tc.ok && (*lat != tc.lat || *lng != tc.lng)) {
			t.Errorf("%s: got %v %v", tc.name, lat, lng)
		}
	}
}

func TestProcessingKeepsALocationAlreadyThere(t *testing.T) {
	ta := newTestApp(t, "ana")
	var al Album
	ta.as("ana").do("POST", "/api/albums", map[string]any{"kind": "trip", "title": "Praia"}, &al)
	path := "/api/albums/" + al.ID
	ta.App.proc.(*fakeProcessor).gps = &[2]float64{-25.43, -49.27}
	fromFile := upload(t, ta, "ana", path, 1000, nil)
	placed := upload(t, ta, "ana", path, 1000, nil)
	// A location already set (brought from Viagem) wins over the file's.
	if _, err := ta.db.Exec(context.Background(), `UPDATE media SET lat = 1, lng = 2 WHERE id = $1`, placed.ID); err != nil {
		t.Fatal(err)
	}
	drain(t, ta)
	var a, b Media
	ta.as("ana").do("GET", "/api/media/"+fromFile.ID, nil, &a)
	ta.as("ana").do("GET", "/api/media/"+placed.ID, nil, &b)
	if a.Lat == nil || *a.Lat != -25.43 || *a.Lng != -49.27 {
		t.Fatalf("from the file: %v %v", a.Lat, a.Lng)
	}
	if *b.Lat != 1 || *b.Lng != 2 {
		t.Fatalf("already placed: %v %v", *b.Lat, *b.Lng)
	}
}
