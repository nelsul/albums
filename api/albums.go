package main

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// Album is one event as the apps see it, from the point of view of one member.
type Album struct {
	ID          string    `json:"id"`
	Kind        string    `json:"kind"`
	Title       string    `json:"title"`
	Place       string    `json:"place"`
	StartsOn    *string   `json:"starts_on"` // YYYY-MM-DD, or null
	EndsOn      *string   `json:"ends_on"`
	InviteCode  string    `json:"invite_code"`
	Role        string    `json:"role"` // the viewer's role: owner or member
	MemberCount int       `json:"member_count"`
	CreatedBy   string    `json:"created_by"`
	CreatedAt   time.Time `json:"created_at"`
	UpdatedAt   time.Time `json:"updated_at"`
	// The cover the owner chose (cover.go): CoverURL is signed; CoverMediaID is set when it's one of
	// the album's photos. Both empty: the apps show the newest photo.
	CoverURL     string  `json:"cover_url,omitempty"`
	CoverMediaID *string `json:"cover_media_id"`
	// AutoCoverURL is the automatic cover (the newest ready photo, signed), so the apps don't ask for
	// a feed page per album to show it. Always sent, empty when there's no picture yet (or the owner
	// chose a cover): an app tells an empty album from an older server that doesn't send it.
	AutoCoverURL string `json:"auto_cover_url"`

	coverObject     string // the bucket key to sign for CoverURL
	coverKey        string // a photo of its own, to delete when replaced
	autoCoverObject string // the bucket key to sign for AutoCoverURL
}

// albumKinds are the kinds of event. Each has its own look and extras in the apps.
var albumKinds = map[string]bool{"trip": true, "wedding": true, "birthday": true, "day_out": true, "night_out": true, "christmas": true, "other": true}

// firstKinds are the kinds every version of the apps knows. An app shows a kind it doesn't know
// as other; apps that came with christmas or later list the kinds they know in the X-Albums-Kinds header.
var firstKinds = map[string]bool{"trip": true, "wedding": true, "birthday": true, "day_out": true, "night_out": true, "other": true}

// knowsKind says whether the app that sent r knows kind (rather than showing it as other).
func knowsKind(r *http.Request, kind string) bool {
	if firstKinds[kind] {
		return true
	}
	for _, k := range strings.Split(r.Header.Get("X-Albums-Kinds"), ",") {
		if strings.TrimSpace(k) == kind {
			return true
		}
	}
	return false
}

const (
	maxTitle = 80
	maxPlace = 120
)

// albumCols selects an Album for the member m (joined as m).
const albumCols = `a.id, a.kind, a.title, a.place, a.starts_on::text, a.ends_on::text, a.invite_code, m.role,
	(SELECT count(*) FROM album_members x WHERE x.album_id = a.id), a.created_by, a.created_at, a.updated_at,
	a.cover_media_id::text, a.cover_key,
	coalesce((SELECT coalesce(nullif(c.display_key, ''), nullif(c.poster_key, ''), nullif(c.thumb_key, ''), c.preview_key)
		FROM media c WHERE c.id = a.cover_media_id), ''),
	coalesce((SELECT coalesce(nullif(c.display_key, ''), nullif(c.poster_key, ''), nullif(c.thumb_key, ''), c.preview_key)
		FROM media c WHERE c.album_id = a.id AND c.status = 'ready'
			AND (c.display_key <> '' OR c.poster_key <> '' OR c.thumb_key <> '' OR c.preview_key <> '')
		ORDER BY coalesce(c.taken_at, c.created_at) DESC, c.id DESC LIMIT 1), '')`

func scanAlbum(row pgx.Row) (Album, error) {
	var al Album
	var mediaKey string
	err := row.Scan(&al.ID, &al.Kind, &al.Title, &al.Place, &al.StartsOn, &al.EndsOn, &al.InviteCode, &al.Role,
		&al.MemberCount, &al.CreatedBy, &al.CreatedAt, &al.UpdatedAt, &al.CoverMediaID, &al.coverKey, &mediaKey, &al.autoCoverObject)
	al.coverObject = al.coverKey
	if al.coverObject == "" {
		al.coverObject = mediaKey
	}
	return al, err
}

// loadAlbum returns an album the user is in, or nil when it doesn't exist or they aren't in it
// (both look the same from outside).
func (a *App) loadAlbum(ctx context.Context, id, userID string) (*Album, error) {
	al, err := scanAlbum(a.db.QueryRow(ctx, `SELECT `+albumCols+`
		FROM albums a JOIN album_members m ON m.album_id = a.id AND m.user_id = $2
		WHERE a.id = $1`, id, userID))
	if isNoRows(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	if err := a.signCover(ctx, &al); err != nil {
		return nil, err
	}
	return &al, nil
}

// signCover fills CoverURL from the chosen cover's bucket key, and AutoCoverURL from the newest
// photo's when there's no chosen cover.
func (a *App) signCover(ctx context.Context, al *Album) error {
	if al.coverObject == "" {
		if al.autoCoverObject == "" {
			return nil
		}
		u, err := a.store.GetURL(ctx, al.autoCoverObject)
		al.AutoCoverURL = u
		return err
	}
	u, err := a.store.GetURL(ctx, al.coverObject)
	al.CoverURL = u
	return err
}

// memberAlbum loads the album in the URL for the current user, or writes a 404.
func (a *App) memberAlbum(w http.ResponseWriter, r *http.Request) (*Album, bool) {
	id, ok := pathID(w, r, "id")
	if !ok {
		return nil, false
	}
	al, err := a.loadAlbum(r.Context(), id, currentUser(r.Context()))
	if err != nil {
		a.serverError(w, r, err)
		return nil, false
	}
	if al == nil {
		writeError(w, 404, "Álbum não encontrado.")
		return nil, false
	}
	return al, true
}

// ownerAlbum is memberAlbum for actions only the owner may take.
func (a *App) ownerAlbum(w http.ResponseWriter, r *http.Request) (*Album, bool) {
	al, ok := a.memberAlbum(w, r)
	if !ok {
		return nil, false
	}
	if al.Role != "owner" {
		writeError(w, 403, "Só quem criou o álbum pode fazer isso.")
		return nil, false
	}
	return al, true
}

func (a *App) handleListAlbums(w http.ResponseWriter, r *http.Request) {
	rows, err := a.db.Query(r.Context(), `SELECT `+albumCols+`
		FROM albums a JOIN album_members m ON m.album_id = a.id AND m.user_id = $1
		ORDER BY coalesce(a.starts_on, a.created_at::date) DESC, a.created_at DESC`, currentUser(r.Context()))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	defer rows.Close()
	out := []Album{}
	for rows.Next() {
		al, err := scanAlbum(rows)
		if err == nil {
			err = a.signCover(r.Context(), &al)
		}
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		out = append(out, al)
	}
	if err := rows.Err(); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, out)
}

func (a *App) handleGetAlbum(w http.ResponseWriter, r *http.Request) {
	if al, ok := a.memberAlbum(w, r); ok {
		writeJSON(w, 200, al)
	}
}

// albumFields are the fields people edit. Validate checks them together.
type albumFields struct {
	Kind     string
	Title    string
	Place    string
	StartsOn *string
	EndsOn   *string
}

// validate normalizes the fields and returns a message for people, or "".
func (f *albumFields) validate() string {
	f.Title = strings.TrimSpace(f.Title)
	f.Place = strings.TrimSpace(f.Place)
	if !albumKinds[f.Kind] {
		return "Escolha o tipo do álbum."
	}
	if f.Title == "" {
		return "Dê um nome ao álbum."
	}
	if utf8.RuneCountInString(f.Title) > maxTitle {
		return "O nome pode ter até 80 letras."
	}
	if utf8.RuneCountInString(f.Place) > maxPlace {
		return "O local pode ter até 120 letras."
	}
	var start, end time.Time
	for _, d := range []struct {
		v *string
		t *time.Time
	}{{f.StartsOn, &start}, {f.EndsOn, &end}} {
		if d.v == nil {
			continue
		}
		t, err := time.Parse(time.DateOnly, *d.v)
		if err != nil {
			return "Data inválida."
		}
		*d.t = t
	}
	if f.StartsOn != nil && f.EndsOn != nil && end.Before(start) {
		return "O fim não pode ser antes do começo."
	}
	return ""
}

func (a *App) handleCreateAlbum(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Kind     string  `json:"kind"`
		Title    string  `json:"title"`
		Place    string  `json:"place"`
		StartsOn *string `json:"starts_on"`
		EndsOn   *string `json:"ends_on"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	f := albumFields(in)
	if msg := f.validate(); msg != "" {
		writeError(w, 400, msg)
		return
	}
	ctx := r.Context()
	me := currentUser(ctx)
	var id string
	err := a.withInviteCode(ctx, func(tx pgx.Tx, code string) error {
		if err := tx.QueryRow(ctx, `INSERT INTO albums (kind, title, place, starts_on, ends_on, invite_code, created_by)
			VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING id`,
			f.Kind, f.Title, f.Place, f.StartsOn, f.EndsOn, code, me).Scan(&id); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `INSERT INTO album_members (album_id, user_id, role) VALUES ($1, $2, 'owner')`, id, me)
		return err
	})
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	al, err := a.loadAlbum(ctx, id, me)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 201, al)
}

// handleUpdateAlbum changes only the fields sent. starts_on and ends_on take null to clear them.
func (a *App) handleUpdateAlbum(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	var in map[string]json.RawMessage
	if !decodeJSON(w, r, &in) {
		return
	}
	f := albumFields{Kind: al.Kind, Title: al.Title, Place: al.Place, StartsOn: al.StartsOn, EndsOn: al.EndsOn}
	targets := map[string]any{"kind": &f.Kind, "title": &f.Title, "place": &f.Place, "starts_on": &f.StartsOn, "ends_on": &f.EndsOn}
	for k, v := range in {
		t, known := targets[k]
		if !known {
			writeError(w, 400, "Requisição inválida.")
			return
		}
		if err := json.Unmarshal(v, t); err != nil {
			writeError(w, 400, "Requisição inválida.")
			return
		}
	}
	// An app that doesn't know the album's kind shows it as other, and Albums Lite 0.1.1 on Android
	// sends the kind it shows with every edit, so an other from such an app keeps the album's kind.
	if f.Kind == "other" && !knowsKind(r, al.Kind) {
		f.Kind = al.Kind
	}
	if msg := f.validate(); msg != "" {
		writeError(w, 400, msg)
		return
	}
	ctx := r.Context()
	if _, err := a.db.Exec(ctx, `UPDATE albums SET kind = $2, title = $3, place = $4, starts_on = $5, ends_on = $6, updated_at = now()
		WHERE id = $1`, al.ID, f.Kind, f.Title, f.Place, f.StartsOn, f.EndsOn); err != nil {
		a.serverError(w, r, err)
		return
	}
	// Photos with no date of their own go with the album's day: they follow it.
	if err := a.guessTaken(ctx, `m2.album_id = $1`, al.ID); err != nil {
		a.serverError(w, r, err)
		return
	}
	updated, err := a.loadAlbum(ctx, al.ID, currentUser(ctx))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, updated)
}

// handleDeleteAlbum deletes the album for everyone, with its photos and videos. Only the
// owner can.
func (a *App) handleDeleteAlbum(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	ctx := r.Context()
	items, err := a.albumMedia(ctx, al.ID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	placeImages := a.placeImageKeys(ctx, al.ID, "")
	if _, err := a.db.Exec(ctx, `DELETE FROM albums WHERE id = $1`, al.ID); err != nil {
		a.serverError(w, r, err)
		return
	}
	a.removeObjects(ctx, items)
	a.removeKeys(ctx, placeImages)
	a.dropOldCover(r, al.coverKey)
	w.WriteHeader(204)
}

// handleNewInviteCode replaces the album's code, so links and QR codes shared before stop
// working. People already in the album stay.
func (a *App) handleNewInviteCode(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	ctx := r.Context()
	var code string
	err := a.withInviteCode(ctx, func(tx pgx.Tx, c string) error {
		code = c
		_, err := tx.Exec(ctx, `UPDATE albums SET invite_code = $2, updated_at = now() WHERE id = $1`, al.ID, c)
		return err
	})
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, map[string]string{"invite_code": code})
}

// inviteAlphabet leaves out letters and digits that are easy to mix up (0/O, 1/I/L).
const inviteAlphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

const inviteCodeLen = 8

func newInviteCode() (string, error) {
	buf := make([]byte, inviteCodeLen)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	for i, b := range buf {
		buf[i] = inviteAlphabet[int(b)%len(inviteAlphabet)]
	}
	return string(buf), nil
}

// normalizeInviteCode accepts codes as people type or read them: any case, with spaces or
// dashes ("rosa-7k2x").
func normalizeInviteCode(s string) string {
	var b strings.Builder
	for _, r := range strings.ToUpper(s) {
		if r == '-' || r == ' ' {
			continue
		}
		b.WriteRune(r)
	}
	return b.String()
}

// withInviteCode runs fn in a transaction with a fresh invite code, trying again with another
// code in the rare case it is already taken.
func (a *App) withInviteCode(ctx context.Context, fn func(tx pgx.Tx, code string) error) error {
	for attempt := 0; ; attempt++ {
		code, err := newInviteCode()
		if err != nil {
			return err
		}
		err = pgx.BeginFunc(ctx, a.db, func(tx pgx.Tx) error { return fn(tx, code) })
		var pgErr *pgconn.PgError
		if attempt < 5 && errors.As(err, &pgErr) && pgErr.Code == "23505" && pgErr.ConstraintName == "albums_invite_code_key" {
			continue
		}
		return err
	}
}
