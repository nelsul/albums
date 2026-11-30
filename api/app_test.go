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
	"strings"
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
	t    *testing.T
	fake *fakeAccounts
	h    http.Handler
}

func newTestApp(t *testing.T, handles ...string) *testApp {
	t.Helper()
	f := newFakeAccounts(handles...)
	a := &App{cfg: Config{AllowedOrigins: []string{"https://albums.nelsul.com"}}, db: testDB(t), accounts: f, log: slog.New(slog.NewTextHandler(io.Discard, nil))}
	return &testApp{App: a, t: t, fake: f, h: a.routes()}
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
