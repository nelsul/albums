package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// These tests need a Postgres they may create databases in (TEST_DATABASE_URL); without it
// they are skipped. Locally, with docker-compose.dev.yml up:
//
//	TEST_DATABASE_URL=postgres://albums:albums@127.0.0.1:5437/albums go test ./...
func testDB(t *testing.T) *pgxpool.Pool {
	t.Helper()
	url := os.Getenv("TEST_DATABASE_URL")
	if url == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	ctx := context.Background()
	admin, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	name := fmt.Sprintf("albums_test_%d", rand.Uint32())
	if _, err := admin.Exec(ctx, `CREATE DATABASE `+name); err != nil {
		t.Fatal(err)
	}
	cfg, err := pgxpool.ParseConfig(url)
	if err != nil {
		t.Fatal(err)
	}
	cfg.ConnConfig.Database = name
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		db.Close()
		_, _ = admin.Exec(context.Background(), `DROP DATABASE `+name+` WITH (FORCE)`)
		admin.Close()
	})
	if err := migrate(ctx, db, slog.New(slog.NewTextHandler(io.Discard, nil))); err != nil {
		t.Fatal(err)
	}
	return db
}

// fakeAccounts stands in for the account service: tokens are "tok-<handle>", as in the local
// account service's test people.
type fakeAccounts struct {
	people map[string]*Account // by handle
	down   bool
}

func newFakeAccounts(handles ...string) *fakeAccounts {
	f := &fakeAccounts{people: map[string]*Account{}}
	for i, h := range handles {
		f.people[h] = &Account{ID: fmt.Sprintf("00000000-0000-4000-8000-%012d", i+1), Email: h + "@example.test", Name: strings.ToUpper(h[:1]) + h[1:], Handle: h, UpdatedAt: time.Unix(1, 0)}
	}
	return f
}

func (f *fakeAccounts) Session(_ context.Context, token string) (*Account, error) {
	if f.down {
		return nil, errors.New("account service down")
	}
	if p, ok := f.people[strings.TrimPrefix(token, "tok-")]; ok && strings.HasPrefix(token, "tok-") {
		c := *p
		return &c, nil
	}
	return nil, nil
}

func (f *fakeAccounts) Forget(string) {}

func (f *fakeAccounts) ByEmail(_ context.Context, emails []string) ([]Account, error) {
	var out []Account
	for _, e := range emails {
		for _, p := range f.people {
			if strings.EqualFold(p.Email, e) {
				out = append(out, *p)
			}
		}
	}
	return out, nil
}

// client calls the API in-process as one person.
type client struct {
	t     *testing.T
	h     http.Handler
	token string
	// header lets a test add headers (Origin, a cookie instead of the bearer token).
	header http.Header
}

type testApp struct {
	*App
	t     *testing.T
	fake  *fakeAccounts
	store *fakeStore
	h     http.Handler
}

func newTestApp(t *testing.T, handles ...string) *testApp {
	t.Helper()
	f := newFakeAccounts(handles...)
	st := newFakeStore()
	a := &App{cfg: Config{AllowedOrigins: []string{"https://albums.nelsul.com"}}, db: testDB(t), store: st, proc: &fakeProcessor{}, accounts: f, log: slog.New(slog.NewTextHandler(io.Discard, nil))}
	return &testApp{App: a, t: t, fake: f, store: st, h: a.routes()}
}

// fakeStore stands in for the bucket. A test "uploads" the parts with put before completing.
type fakeStore struct {
	mu      sync.Mutex
	uploads map[string]string // key → upload id
	parts   map[string]int64  // key → bytes the app sent
	objects map[string]int64  // key → size
	removed []string
}

func newFakeStore() *fakeStore {
	return &fakeStore{uploads: map[string]string{}, parts: map[string]int64{}, objects: map[string]int64{}}
}

func (s *fakeStore) NewUpload(_ context.Context, key, _ string) (string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	id := fmt.Sprintf("up-%d", len(s.uploads)+1)
	s.uploads[key] = id
	return id, nil
}

func (s *fakeStore) PartURL(_ context.Context, key, uploadID string, part int) (string, error) {
	return fmt.Sprintf("https://bucket.test/%s?partNumber=%d&uploadId=%s", key, part, uploadID), nil
}

// object stores a whole file at once (a copy from another bucket).
func (s *fakeStore) object(key string, n int64) {
	s.mu.Lock()
	s.objects[key] = n
	s.mu.Unlock()
}

func (s *fakeStore) put(key string, n int64) {
	s.mu.Lock()
	s.parts[key] += n
	s.mu.Unlock()
}

func (s *fakeStore) Complete(_ context.Context, key, uploadID string, etags []string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.uploads[key] != uploadID || s.parts[key] == 0 {
		return errors.New("no such upload or no parts")
	}
	delete(s.uploads, key)
	s.objects[key] = s.parts[key]
	return nil
}

func (s *fakeStore) Abort(_ context.Context, key, _ string) error {
	s.mu.Lock()
	delete(s.uploads, key)
	s.removed = append(s.removed, key)
	s.mu.Unlock()
	return nil
}

func (s *fakeStore) Size(_ context.Context, key string) (int64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	n, ok := s.objects[key]
	if !ok {
		return 0, errors.New("no such object")
	}
	return n, nil
}

func (s *fakeStore) GetURL(_ context.Context, key string) (string, error) {
	return "https://bucket.test/" + key + "?signed", nil
}

func (s *fakeStore) Download(_ context.Context, key, dest string) error {
	s.mu.Lock()
	n, ok := s.objects[key]
	s.mu.Unlock()
	if !ok {
		return errors.New("no such object")
	}
	return os.WriteFile(dest, make([]byte, n), 0o600)
}

func (s *fakeStore) PutFile(_ context.Context, key, path, _ string) error {
	info, err := os.Stat(path)
	if err != nil {
		return err
	}
	s.mu.Lock()
	s.objects[key] = info.Size()
	s.mu.Unlock()
	return nil
}

func (s *fakeStore) PutBytes(_ context.Context, key string, data []byte, _ string) error {
	s.mu.Lock()
	s.objects[key] = int64(len(data))
	s.mu.Unlock()
	return nil
}

func (s *fakeStore) has(key string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	_, ok := s.objects[key]
	return ok
}

// fakeProcessor writes small files instead of running libvips and ffmpeg. fail makes it fail.
type fakeProcessor struct {
	mu    sync.Mutex
	fail  bool
	calls int
	// videoGate, when set, holds every video until it is closed (a slow video).
	videoGate chan struct{}
	// gps, when set, is the location "read" from every photo.
	gps *[2]float64
}

func (p *fakeProcessor) make(dir string, names ...string) (map[string]string, error) {
	p.mu.Lock()
	p.calls++
	fail := p.fail
	p.mu.Unlock()
	if fail {
		return nil, errors.New("cannot decode")
	}
	out := map[string]string{}
	for _, n := range names {
		f := filepath.Join(dir, n)
		if err := os.WriteFile(f, []byte("x"), 0o600); err != nil {
			return nil, err
		}
		out[n] = f
	}
	return out, nil
}

func (p *fakeProcessor) Photo(_ context.Context, _, dir string) (Derived, error) {
	f, err := p.make(dir, "thumb.webp", "display.webp")
	if err != nil {
		return Derived{}, err
	}
	d := Derived{Thumb: f["thumb.webp"], Display: f["display.webp"], Placeholder: "data:image/jpeg;base64,AAA=", Width: 1200, Height: 1600}
	if p.gps != nil {
		d.Lat, d.Lng = &p.gps[0], &p.gps[1]
	}
	return d, nil
}

func (p *fakeProcessor) Video(ctx context.Context, _, dir string) (Derived, error) {
	if p.videoGate != nil {
		select {
		case <-p.videoGate:
		case <-ctx.Done():
			return Derived{}, ctx.Err()
		}
	}
	f, err := p.make(dir, "thumb.webp", "poster.webp", "video.mp4")
	if err != nil {
		return Derived{}, err
	}
	return Derived{Thumb: f["thumb.webp"], Poster: f["poster.webp"], Video: f["video.mp4"], Placeholder: "data:image/jpeg;base64,AAA=", Width: 1280, Height: 720, Duration: 12.5}, nil
}

func (s *fakeStore) Remove(_ context.Context, keys []string) error {
	s.mu.Lock()
	for _, k := range keys {
		delete(s.objects, k)
		s.removed = append(s.removed, k)
	}
	s.mu.Unlock()
	return nil
}

// as is a client logged in as one of the fake people.
func (ta *testApp) as(handle string) *client {
	return &client{t: ta.t, h: ta.h, token: "tok-" + handle}
}

// anonymous is a client with no session.
func (ta *testApp) anonymous() *client {
	return &client{t: ta.t, h: ta.h}
}

// do sends a request and decodes a JSON answer into out (when not nil). It returns the status.
func (c *client) do(method, path string, body any, out any) int {
	c.t.Helper()
	var rd io.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			c.t.Fatal(err)
		}
		rd = strings.NewReader(string(b))
	}
	req := httptest.NewRequest(method, path, rd)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if c.token != "" {
		req.Header.Set("Authorization", "Bearer "+c.token)
	}
	for k, v := range c.header {
		req.Header[k] = v
	}
	rec := httptest.NewRecorder()
	c.h.ServeHTTP(rec, req)
	if out != nil && rec.Body.Len() > 0 {
		if err := json.Unmarshal(rec.Body.Bytes(), out); err != nil {
			c.t.Fatalf("%s %s: decode %q: %v", method, path, rec.Body.String(), err)
		}
	}
	return rec.Code
}

// apiError is the body of an error answer.
type apiError struct {
	Error string `json:"error"`
}
