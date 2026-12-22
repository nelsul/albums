package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/http"
	"regexp"
	"strings"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
)

type ctxKey int

const (
	userKey ctxKey = iota + 1
	accountKey
	tokenKey
)

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

// writeError sends {"error": msg}. Messages are shown to people, so they are in Portuguese.
func writeError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]string{"error": msg})
}

// serverError logs what went wrong and answers 500. A request its own app cancelled (the person left the
// screen) is no failure: nobody reads the answer, and it filled the log with errors.
func (a *App) serverError(w http.ResponseWriter, r *http.Request, err error) {
	if errors.Is(r.Context().Err(), context.Canceled) {
		a.log.Debug("request cancelled by the client", "path", r.URL.Path)
		w.WriteHeader(499)
		return
	}
	a.log.Error("request failed", "path", r.URL.Path, "err", err)
	writeError(w, 500, "Algo deu errado. Tente de novo.")
}

func decodeJSON(w http.ResponseWriter, r *http.Request, v any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, 1<<20)
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		writeError(w, 400, "Requisição inválida.")
		return false
	}
	return true
}

func currentUser(ctx context.Context) string {
	id, _ := ctx.Value(userKey).(string)
	return id
}

var uuidRe = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)

// pathID returns a validated UUID URL parameter, or writes a 404.
func pathID(w http.ResponseWriter, r *http.Request, name string) (string, bool) {
	id := chi.URLParam(r, name)
	if !uuidRe.MatchString(id) {
		writeError(w, 404, "Não encontrado.")
		return "", false
	}
	return id, true
}

func isNoRows(err error) bool { return errors.Is(err, pgx.ErrNoRows) }

func hashToken(s string) string {
	sum := sha256.Sum256([]byte(s))
	return hex.EncodeToString(sum[:])
}

// sessionToken is the account service's session, from the apps' "Authorization: Bearer"
// header or, for web pages under nelsul.com, the shared nelsul_session cookie.
func sessionToken(r *http.Request) string {
	if h := r.Header.Get("Authorization"); strings.HasPrefix(h, "Bearer ") {
		return strings.TrimSpace(strings.TrimPrefix(h, "Bearer "))
	}
	if c, err := r.Cookie(sessionCookie); err == nil {
		return c.Value
	}
	return ""
}

// checkOrigin refuses requests that change data from web pages other than the allowed ones.
// Every *.nelsul.com page is the same "site" for the session cookie, so without this any of
// them could post here as the person. The Android apps send no Origin and a bearer token.
func (a *App) checkOrigin(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.Method {
		case http.MethodGet, http.MethodHead, http.MethodOptions:
		default:
			if origin := r.Header.Get("Origin"); origin != "" && !a.originAllowed(origin) {
				writeError(w, 403, "Origem não permitida.")
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

func (a *App) originAllowed(origin string) bool {
	for _, o := range a.cfg.AllowedOrigins {
		if strings.EqualFold(o, origin) {
			return true
		}
	}
	return false
}
