package main

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"path"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
)

// Media is a photo or video in an album.
type Media struct {
	ID           string     `json:"id"`
	AlbumID      string     `json:"album_id"`
	Kind         string     `json:"kind"` // photo or video
	ContentType  string     `json:"content_type"`
	SizeBytes    int64      `json:"size_bytes"`
	OriginalName string     `json:"original_name"`
	TakenAt      *time.Time `json:"taken_at"`
	// TakenGuessed: taken_at is the album's first day at noon, not a date from the file, which has
	// none (guessTaken). Its day is likely; its hour means nothing.
	TakenGuessed bool      `json:"taken_guessed"`
	Status       string    `json:"status"` // uploading or ready
	Uploader     Person    `json:"uploader"`
	CreatedAt    time.Time `json:"created_at"`
	// URL reads the original file. It is signed once a day, so it stays the same all day;
	// cache by the path without the query, which never changes. Only for ready media.
	URL string `json:"url,omitempty"`

	// The optimized versions (process.go). processing: pending, done or failed. Until done, show
	// PreviewURL (the uploader's phone sends it first) over Placeholder, a tiny blurred data: URI.
	Processing  string   `json:"processing"`
	Width       *int     `json:"width"`
	Height      *int     `json:"height"`
	DurationS   *float64 `json:"duration_s"`
	Placeholder string   `json:"placeholder"`
	ThumbURL    string   `json:"thumb_url,omitempty"`
	DisplayURL  string   `json:"display_url,omitempty"`
	PosterURL   string   `json:"poster_url,omitempty"`
	VideoURL    string   `json:"video_url,omitempty"`
	PreviewURL  string   `json:"preview_url,omitempty"`

	// Caption is what the sender wrote about it. Lat and Lng are where it was taken, from the
	// file's GPS (null when unknown).
	Caption string   `json:"caption"`
	Lat     *float64 `json:"lat"`
	Lng     *float64 `json:"lng"`

	// Likes and comments (reactions.go). liked: whether the person asking liked it.
	LikeCount    int  `json:"like_count"`
	Liked        bool `json:"liked"`
	CommentCount int  `json:"comment_count"`

	objectKey  string
	uploadID   string
	previewKey string
	thumbKey   string
	displayKey string
	posterKey  string
	videoKey   string
}

// keys is every object of a media item: the original and its versions.
func (md Media) keys() []string {
	var out []string
	for _, k := range []string{md.objectKey, md.previewKey, md.thumbKey, md.displayKey, md.posterKey, md.videoKey} {
		if k != "" {
			out = append(out, k)
		}
	}
	return out
}

// mediaTypes are the files the apps may upload, with their kind and file extension.
var mediaTypes = map[string]struct{ kind, ext string }{
	"image/jpeg": {"photo", "jpg"},
	"image/heic": {"photo", "heic"},
	"image/heif": {"photo", "heif"},
	"image/png":  {"photo", "png"},
	"image/webp": {"photo", "webp"},
	"image/avif": {"photo", "avif"},
	// iPhone ProRAW: libvips reads the full-size picture stored next to the raw data.
	"image/x-adobe-dng": {"photo", "dng"},
	"image/dng":         {"photo", "dng"},
	"video/mp4":         {"video", "mp4"},
	"video/quicktime":   {"video", "mov"},
	"video/3gpp":        {"video", "3gp"},
	"video/webm":        {"video", "webm"},
}

const (
	// partSize is the size of each uploaded part but the last. S3 needs at least 5 MiB.
	partSize      = 16 << 20
	maxPhotoBytes = 200 << 20
	maxVideoBytes = 4 << 30
	// maxPartsPerCall keeps the answer to /parts small; the app asks again for more.
	maxPartsPerCall = 100
	// maxFeedPage was 100: the apps load a whole album, and 5,000 photos were 50 requests in a row.
	maxFeedPage = 500
)

func partCount(size int64) int { return int((size + partSize - 1) / partSize) }

const mediaCols = `m.id, m.album_id, m.kind, m.content_type, m.size_bytes, m.original_name, m.taken_at, m.status,
	u.id, u.name, u.handle, u.avatar_url, m.created_at, m.object_key, m.upload_id,
	m.processing, m.width, m.height, m.duration_s, m.placeholder, m.preview_key, m.thumb_key, m.display_key, m.poster_key, m.video_key,
	m.caption, m.lat, m.lng, m.taken_guessed`

func scanMedia(row pgx.Row) (Media, error) {
	var md Media
	err := row.Scan(&md.ID, &md.AlbumID, &md.Kind, &md.ContentType, &md.SizeBytes, &md.OriginalName, &md.TakenAt, &md.Status,
		&md.Uploader.ID, &md.Uploader.Name, &md.Uploader.Handle, &md.Uploader.AvatarURL, &md.CreatedAt, &md.objectKey, &md.uploadID,
		&md.Processing, &md.Width, &md.Height, &md.DurationS, &md.Placeholder, &md.previewKey, &md.thumbKey, &md.displayKey, &md.posterKey, &md.videoKey,
		&md.Caption, &md.Lat, &md.Lng, &md.TakenGuessed)
	return md, err
}

// guessZone is where an album's day is a day: the people are in Brazil (the server's TZ too).
const guessZone = "America/Sao_Paulo"

// guessTaken gives a date to the media that `where` picks ($1 is arg; the media are m2) and that
// have none of their own: neither the app nor the file said when they were taken (photos that came
// through a chat app, screenshots). Sent during the album's days, or the day after, the moment they
// were sent is a fair answer and stays (taken_at null). Sent later, they are old photos of that
// event: they go with the album's first day, at noon, marked taken_guessed, instead of standing at
// the top of every feed as if taken when they were sent. A guess follows the album's days when
// those change, and goes away when the album has no days.
func (a *App) guessTaken(ctx context.Context, where string, arg any) error {
	_, err := a.db.Exec(ctx, `UPDATE media m SET taken_at = g.at, taken_guessed = g.at IS NOT NULL
		FROM (SELECT m2.id, CASE WHEN al.starts_on IS NOT NULL
				AND (m2.created_at AT TIME ZONE '`+guessZone+`')::date > coalesce(al.ends_on, al.starts_on) + 1
			THEN (al.starts_on + time '12:00') AT TIME ZONE '`+guessZone+`' END AS at
			FROM media m2 JOIN albums al ON al.id = m2.album_id
			WHERE (m2.taken_at IS NULL OR m2.taken_guessed) AND m2.processing <> 'pending' AND `+where+`) g
		WHERE m.id = g.id AND (m.taken_at IS DISTINCT FROM g.at OR m.taken_guessed <> (g.at IS NOT NULL))`, arg)
	return err
}

// withURL signs the read URLs: the original once it's complete, and every version that exists.
func (a *App) withURL(ctx context.Context, md *Media) error {
	sign := func(key string, dst *string) error {
		if key == "" {
			return nil
		}
		u, err := a.store.GetURL(ctx, key)
		*dst = u
		return err
	}
	if md.Status == "ready" {
		if err := sign(md.objectKey, &md.URL); err != nil {
			return err
		}
	}
	for _, s := range []struct {
		key string
		dst *string
	}{{md.thumbKey, &md.ThumbURL}, {md.displayKey, &md.DisplayURL}, {md.posterKey, &md.PosterURL}, {md.videoKey, &md.VideoURL}, {md.previewKey, &md.PreviewURL}} {
		if err := sign(s.key, s.dst); err != nil {
			return err
		}
	}
	return nil
}

// moment is when it happened: when taken, else when sent. The feed is sorted by it.
func (md Media) moment() time.Time {
	if md.TakenAt != nil {
		return *md.TakenAt
	}
	return md.CreatedAt
}

// memberMedia loads the media in the URL when the current person is in its album, or
// writes a 404. It also returns the viewer's album, for the owner checks.
func (a *App) memberMedia(w http.ResponseWriter, r *http.Request) (*Media, *Album, bool) {
	id, ok := pathID(w, r, "id")
	if !ok {
		return nil, nil, false
	}
	ctx := r.Context()
	md, err := scanMedia(a.db.QueryRow(ctx, `SELECT `+mediaCols+` FROM media m JOIN users u ON u.id = m.uploader_id WHERE m.id = $1`, id))
	if isNoRows(err) {
		writeError(w, 404, "Foto ou vídeo não encontrado.")
		return nil, nil, false
	}
	if err != nil {
		a.serverError(w, r, err)
		return nil, nil, false
	}
	al, err := a.loadAlbum(ctx, md.AlbumID, currentUser(ctx))
	if err != nil {
		a.serverError(w, r, err)
		return nil, nil, false
	}
	if al == nil {
		writeError(w, 404, "Foto ou vídeo não encontrado.")
		return nil, nil, false
	}
	return &md, al, true
}

// handleStartUpload creates the media row and starts a multipart upload in the bucket. The
// app then asks for part URLs, PUTs each part straight to the bucket and calls complete.
func (a *App) handleStartUpload(w http.ResponseWriter, r *http.Request) {
	al, ok := a.memberAlbum(w, r)
	if !ok {
		return
	}
	var in struct {
		Filename    string     `json:"filename"`
		ContentType string     `json:"content_type"`
		Size        int64      `json:"size"`
		TakenAt     *time.Time `json:"taken_at"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	t, known := mediaTypes[strings.ToLower(in.ContentType)]
	if !known {
		writeError(w, 400, "Formato não suportado. Envie fotos (JPG, HEIC, PNG, WEBP, DNG) ou vídeos (MP4, MOV).")
		return
	}
	limit, what := int64(maxPhotoBytes), "Fotos podem ter até 200 MB."
	if t.kind == "video" {
		limit, what = maxVideoBytes, "Vídeos podem ter até 4 GB."
	}
	if in.Size <= 0 || in.Size > limit {
		writeError(w, 400, what)
		return
	}
	name := path.Base(strings.ReplaceAll(strings.TrimSpace(in.Filename), `\`, "/"))
	if name == "." || name == "/" {
		name = ""
	}
	if utf8.RuneCountInString(name) > 200 {
		name = string([]rune(name)[:200])
	}
	ctx := r.Context()
	var id string
	if err := a.db.QueryRow(ctx, `SELECT gen_random_uuid()`).Scan(&id); err != nil {
		a.serverError(w, r, err)
		return
	}
	key := fmt.Sprintf("originals/%s/%s.%s", al.ID, id, t.ext)
	uploadID, err := a.store.NewUpload(ctx, key, strings.ToLower(in.ContentType))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if _, err := a.db.Exec(ctx, `INSERT INTO media (id, album_id, uploader_id, kind, content_type, size_bytes, original_name, taken_at, object_key, upload_id)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
		id, al.ID, currentUser(ctx), t.kind, strings.ToLower(in.ContentType), in.Size, name, in.TakenAt, key, uploadID); err != nil {
		_ = a.store.Abort(ctx, key, uploadID)
		a.serverError(w, r, err)
		return
	}
	md, err := scanMedia(a.db.QueryRow(ctx, `SELECT `+mediaCols+` FROM media m JOIN users u ON u.id = m.uploader_id WHERE m.id = $1`, id))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 201, map[string]any{"media": md, "part_size": partSize, "part_count": partCount(in.Size)})
}

// uploadingMine checks the media is the current person's upload, still in progress.
func uploadingMine(w http.ResponseWriter, r *http.Request, md *Media) bool {
	if md.Uploader.ID != currentUser(r.Context()) {
		writeError(w, 403, "Só quem está enviando pode fazer isso.")
		return false
	}
	if md.Status != "uploading" {
		writeError(w, 409, "Esse envio já terminou.")
		return false
	}
	return true
}

// handlePartURLs signs PUT URLs for the parts the app asks for (numbered from 1). Each works
// for an hour; an app resuming later asks again.
func (a *App) handlePartURLs(w http.ResponseWriter, r *http.Request) {
	md, _, ok := a.memberMedia(w, r)
	if !ok || !uploadingMine(w, r, md) {
		return
	}
	var in struct {
		Parts []int `json:"parts"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	count := partCount(md.SizeBytes)
	if len(in.Parts) == 0 || len(in.Parts) > maxPartsPerCall {
		writeError(w, 400, "Peça de 1 a 100 partes por vez.")
		return
	}
	type partURL struct {
		Number int    `json:"number"`
		URL    string `json:"url"`
	}
	out := make([]partURL, 0, len(in.Parts))
	for _, n := range in.Parts {
		if n < 1 || n > count {
			writeError(w, 400, "Parte inválida.")
			return
		}
		u, err := a.store.PartURL(r.Context(), md.objectKey, md.uploadID, n)
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		out = append(out, partURL{Number: n, URL: u})
	}
	writeJSON(w, 200, map[string]any{"parts": out})
}

// handleCompleteUpload joins the parts and checks the file has the size announced.
//
// It goes to the end even if the phone hangs up meanwhile (a connection dropping right here is
// common on mobile data): stopped between joining the file and marking it ready, the upload was
// left joined in the bucket and "uploading" in the database, and asking again answered 400. For
// the same reason a file that is already there, whole, counts as joined.
func (a *App) handleCompleteUpload(w http.ResponseWriter, r *http.Request) {
	md, _, ok := a.memberMedia(w, r)
	if !ok || !uploadingMine(w, r, md) {
		return
	}
	var in struct {
		ETags []string `json:"etags"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	if len(in.ETags) != partCount(md.SizeBytes) {
		writeError(w, 400, "Faltam partes do arquivo.")
		return
	}
	ctx := context.WithoutCancel(r.Context())
	if err := a.store.Complete(ctx, md.objectKey, md.uploadID, in.ETags); err != nil {
		// Joined by an earlier "complete" that never got to mark it ready? Then the file is there.
		if n, serr := a.store.Size(ctx, md.objectKey); serr != nil || n != md.SizeBytes {
			a.log.Warn("complete upload", "media", md.ID, "err", err)
			writeError(w, 400, "Não deu para juntar as partes do arquivo. Envie de novo as que faltam.")
			return
		}
	}
	size, err := a.store.Size(ctx, md.objectKey)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if size != md.SizeBytes {
		_ = a.store.Remove(ctx, []string{md.objectKey})
		if _, err := a.db.Exec(ctx, `DELETE FROM media WHERE id = $1`, md.ID); err != nil {
			a.serverError(w, r, err)
			return
		}
		writeError(w, 400, "O arquivo chegou com um tamanho diferente do esperado. Envie de novo.")
		return
	}
	if _, err := a.db.Exec(ctx, `UPDATE media SET status = 'ready', upload_id = '', ready_at = now() WHERE id = $1`, md.ID); err != nil {
		a.serverError(w, r, err)
		return
	}
	md.Status, md.uploadID = "ready", ""
	a.wakeWorker(md.Kind)
	a.notifyMedia(ctx, md.AlbumID, md.Uploader.ID, md.ID)
	if err := a.withURL(ctx, md); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, md)
}

func (a *App) handleGetMedia(w http.ResponseWriter, r *http.Request) {
	md, _, ok := a.memberMedia(w, r)
	if !ok {
		return
	}
	if md.Status != "ready" && md.previewKey == "" && md.Uploader.ID != currentUser(r.Context()) {
		writeError(w, 404, "Foto ou vídeo não encontrado.")
		return
	}
	if err := a.withURL(r.Context(), md); err != nil {
		a.serverError(w, r, err)
		return
	}
	items := []Media{*md}
	if err := a.withReactions(r.Context(), items, currentUser(r.Context())); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, items[0])
}

const maxCaptionRunes = 2000

// handleUpdateMedia lets whoever sent a photo change its caption.
func (a *App) handleUpdateMedia(w http.ResponseWriter, r *http.Request) {
	md, _, ok := a.memberMedia(w, r)
	if !ok {
		return
	}
	if md.Uploader.ID != currentUser(r.Context()) {
		writeError(w, 403, "Só quem enviou pode mudar a legenda.")
		return
	}
	var in struct {
		Caption *string `json:"caption"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	if in.Caption != nil {
		c := strings.TrimSpace(*in.Caption)
		if utf8.RuneCountInString(c) > maxCaptionRunes {
			writeError(w, 400, "Legendas podem ter até 2000 caracteres.")
			return
		}
		if _, err := a.db.Exec(r.Context(), `UPDATE media SET caption = $2 WHERE id = $1`, md.ID, c); err != nil {
			a.serverError(w, r, err)
			return
		}
		md.Caption = c
	}
	if err := a.withURL(r.Context(), md); err != nil {
		a.serverError(w, r, err)
		return
	}
	items := []Media{*md}
	if err := a.withReactions(r.Context(), items, currentUser(r.Context())); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, items[0])
}

// handleDeleteMedia lets the person who sent it, or the album's owner, delete a photo or
// video. An upload in progress is cancelled.
func (a *App) handleDeleteMedia(w http.ResponseWriter, r *http.Request) {
	md, al, ok := a.memberMedia(w, r)
	if !ok {
		return
	}
	if md.Uploader.ID != currentUser(r.Context()) && al.Role != "owner" {
		writeError(w, 403, "Só quem enviou ou quem criou o álbum pode apagar.")
		return
	}
	ctx := r.Context()
	if _, err := a.db.Exec(ctx, `DELETE FROM media WHERE id = $1`, md.ID); err != nil {
		a.serverError(w, r, err)
		return
	}
	a.removeObjects(ctx, []Media{*md})
	w.WriteHeader(204)
}

// removeObjects deletes the files of media rows already deleted, aborting unfinished
// uploads. A failure is only logged: the rows are gone, so nobody can reach the files.
func (a *App) removeObjects(ctx context.Context, items []Media) {
	var keys []string
	for _, md := range items {
		if md.uploadID != "" {
			if err := a.store.Abort(ctx, md.objectKey, md.uploadID); err != nil {
				a.log.Warn("abort upload", "key", md.objectKey, "err", err)
			}
			if md.previewKey != "" {
				keys = append(keys, md.previewKey)
			}
			continue
		}
		keys = append(keys, md.keys()...)
	}
	if len(keys) > 0 {
		if err := a.store.Remove(ctx, keys); err != nil {
			a.log.Warn("remove objects", "err", err)
		}
	}
}

// handleListMedia is the album's feed: ready photos and videos, newest moment first (when
// taken, else when sent). Pages are cut with ?before=<next> from the previous page.
func (a *App) handleListMedia(w http.ResponseWriter, r *http.Request) {
	al, ok := a.memberAlbum(w, r)
	if !ok {
		return
	}
	a.writeFeed(w, r, `m.album_id = $1`, al.ID)
}

// handleFeed is the home feed: the photos and videos of every album the person is in, in one
// list, newest moment first. The same items, order and pages as an album's feed; each item's
// album_id says which album it is from.
func (a *App) handleFeed(w http.ResponseWriter, r *http.Request) {
	a.writeFeed(w, r, `m.album_id IN (SELECT album_id FROM album_members WHERE user_id = $1)`, currentUser(r.Context()))
}

// writeFeed answers a page of the media that `where` picks ($1 is arg), newest moment first.
func (a *App) writeFeed(w http.ResponseWriter, r *http.Request, where string, arg any) {
	limit := 50
	if s := r.URL.Query().Get("limit"); s != "" {
		n, err := strconv.Atoi(s)
		if err != nil || n < 1 || n > maxFeedPage {
			writeError(w, 400, "Requisição inválida.")
			return
		}
		limit = n
	}
	beforeT, beforeID := time.Now().Add(100*365*24*time.Hour), "ffffffff-ffff-ffff-ffff-ffffffffffff"
	if c := r.URL.Query().Get("before"); c != "" {
		t, id, ok := parseCursor(c)
		if !ok {
			writeError(w, 400, "Requisição inválida.")
			return
		}
		beforeT, beforeID = t, id
	}
	ctx := r.Context()
	// Ready files, and files still uploading whose phone already sent a low-res preview: everyone
	// sees the photo at once, sharpening as the original and its versions arrive.
	rows, err := a.db.Query(ctx, `SELECT `+mediaCols+`
		FROM media m JOIN users u ON u.id = m.uploader_id
		WHERE `+where+` AND (m.status = 'ready' OR m.preview_key <> '')
			AND (coalesce(m.taken_at, m.created_at), m.id) < ($2, $3::uuid)
		ORDER BY coalesce(m.taken_at, m.created_at) DESC, m.id DESC
		LIMIT $4`, arg, beforeT, beforeID, limit+1)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	items := []Media{}
	for rows.Next() {
		md, err := scanMedia(rows)
		if err != nil {
			rows.Close()
			a.serverError(w, r, err)
			return
		}
		items = append(items, md)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		a.serverError(w, r, err)
		return
	}
	var next *string
	if len(items) > limit {
		items = items[:limit]
		c := formatCursor(items[limit-1].moment(), items[limit-1].ID)
		next = &c
	}
	for i := range items {
		if err := a.withURL(ctx, &items[i]); err != nil {
			a.serverError(w, r, err)
			return
		}
	}
	if err := a.withReactions(ctx, items, currentUser(ctx)); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, map[string]any{"items": items, "next": next})
}

// A cursor is "<unix microseconds>_<media id>" of the last item of a page.
func formatCursor(t time.Time, id string) string {
	return strconv.FormatInt(t.UnixMicro(), 10) + "_" + id
}

func parseCursor(s string) (time.Time, string, bool) {
	us, id, found := strings.Cut(s, "_")
	n, err := strconv.ParseInt(us, 10, 64)
	if !found || err != nil || !uuidRe.MatchString(id) {
		return time.Time{}, "", false
	}
	return time.UnixMicro(n), id, true
}

// albumMedia lists every media row of an album, for removing its files.
func (a *App) albumMedia(ctx context.Context, albumID string) ([]Media, error) {
	rows, err := a.db.Query(ctx, `SELECT object_key, upload_id, preview_key, thumb_key, display_key, poster_key, video_key FROM media WHERE album_id = $1`, albumID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Media
	for rows.Next() {
		var md Media
		if err := rows.Scan(&md.objectKey, &md.uploadID, &md.previewKey, &md.thumbKey, &md.displayKey, &md.posterKey, &md.videoKey); err != nil {
			return nil, err
		}
		out = append(out, md)
	}
	return out, rows.Err()
}

// staleUploadAge is how long an unfinished upload may wait for the app to come back.
const staleUploadAge = 3 * 24 * time.Hour

// cleanStaleUploads cancels uploads the app never finished, so their parts don't stay in
// the bucket. It runs every hour.
func (a *App) cleanStaleUploads(ctx context.Context) {
	for {
		if err := a.cleanStaleUploadsOnce(ctx); err != nil && ctx.Err() == nil {
			a.log.Warn("clean stale uploads", "err", err)
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(time.Hour):
		}
	}
}

func (a *App) cleanStaleUploadsOnce(ctx context.Context) error {
	rows, err := a.db.Query(ctx, `DELETE FROM media WHERE status = 'uploading' AND created_at < now() - $1::interval
		RETURNING object_key, upload_id, preview_key`, fmt.Sprintf("%d seconds", int(staleUploadAge.Seconds())))
	if err != nil {
		return err
	}
	var stale []Media
	for rows.Next() {
		var md Media
		if err := rows.Scan(&md.objectKey, &md.uploadID, &md.previewKey); err != nil {
			rows.Close()
			return err
		}
		stale = append(stale, md)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		return err
	}
	a.removeObjects(ctx, stale)
	return nil
}

const maxPreviewBytes = 512 << 10

// handleUploadPreview takes the low-res picture the uploader's phone makes before sending the original
// (a JPEG or WebP, up to 512 KB). The album shows it to everyone until the optimized versions are ready.
func (a *App) handleUploadPreview(w http.ResponseWriter, r *http.Request) {
	md, _, ok := a.memberMedia(w, r)
	if !ok {
		return
	}
	if md.Uploader.ID != currentUser(r.Context()) {
		writeError(w, 403, "Só quem está enviando pode fazer isso.")
		return
	}
	ctype := strings.ToLower(strings.TrimSpace(strings.Split(r.Header.Get("Content-Type"), ";")[0]))
	ext := map[string]string{"image/jpeg": "jpg", "image/webp": "webp"}[ctype]
	if ext == "" {
		writeError(w, 400, "A prévia deve ser JPEG ou WEBP.")
		return
	}
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxPreviewBytes+1))
	if err != nil || len(data) == 0 || len(data) > maxPreviewBytes {
		writeError(w, 400, "A prévia pode ter até 512 KB.")
		return
	}
	if md.Processing == "done" {
		// The real versions already exist: nothing to do.
		w.WriteHeader(204)
		return
	}
	ctx := r.Context()
	key := derivedBase(md.AlbumID, md.ID) + "preview." + ext
	if err := a.store.PutBytes(ctx, key, data, ctype); err != nil {
		a.serverError(w, r, err)
		return
	}
	if _, err := a.db.Exec(ctx, `UPDATE media SET preview_key = $2 WHERE id = $1 AND processing <> 'done'`, md.ID, key); err != nil {
		a.serverError(w, r, err)
		return
	}
	w.WriteHeader(204)
}
