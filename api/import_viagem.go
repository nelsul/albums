package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"os/signal"
	"path"
	"strings"
	"sync"
	"syscall"
	"time"
	"unicode/utf8"

	"github.com/minio/minio-go/v7"
	"github.com/minio/minio-go/v7/pkg/credentials"
)

// "albums import-viagem" brings Viagem (curitiba-trip, viagem.nelsul.com), the app Albums grew
// out of, into one Albums album: Curitiba. It runs once, by hand, on the server.
//
//   - People: everyone in Viagem already has an account (same email). The server script exports the
//     accounts' ids and emails from the account service's database (read-only); the importer matches
//     Viagem's people by email and asks the account service for each one by id. Nobody is created.
//   - Photos and videos: the originals are copied bucket to bucket, with who sent them, when they
//     were taken and sent, the caption and the location. Viagem's thumbnail becomes the preview, so
//     the album shows everything at once while the media worker makes the Albums versions.
//   - Likes and comments on photos come too, and the itinerary (Roteiro): places, each day's title
//     and stops with "Fomos!", and the stays with who slept where (import_viagem_roteiro.go).
//     Check-ins, favorites, places' own photos and Cotinha don't (Albums has none).
//
// Input: the JSON from viagem/export.sql (VIAGEM_EXPORT), the accounts from viagem/accounts.sql
// (VIAGEM_ACCOUNTS) and Viagem's bucket (VIAGEM_S3_BUCKET).
// Without IMPORT_APPLY=true it only checks and counts. It keeps Viagem's ids, so running it
// again skips what is already there. Its log is public (GitHub Actions): it prints counts and
// ids, never emails, names or captions.

const (
	viagemAlbumID = "c0717b0e-3a8f-4e5e-9d0a-5b1d2f7a9c11"
	viagemTitle   = "Curitiba"
	viagemPlace   = "Curitiba, PR"
	viagemStarts  = "2026-11-11"
	viagemEnds    = "2026-11-18"
)

type viagemExport struct {
	Users []struct {
		ID    string `json:"id"`
		Email string `json:"email"`
	} `json:"users"`
	Media []viagemMedia `json:"media"`
	Likes []struct {
		UserID    string    `json:"user_id"`
		MediaID   string    `json:"media_id"`
		CreatedAt time.Time `json:"created_at"`
	} `json:"likes"`
	Comments []struct {
		ID        string    `json:"id"`
		UserID    string    `json:"user_id"`
		MediaID   string    `json:"media_id"`
		Body      string    `json:"body"`
		CreatedAt time.Time `json:"created_at"`
	} `json:"comments"`
	Roteiro viagemRoteiro `json:"roteiro"`
}

// knownAccount is an account's id and email, from the account service's database.
type knownAccount struct {
	ID    string `json:"id"`
	Email string `json:"email"`
}

type viagemMedia struct {
	ID           string     `json:"id"`
	UserID       string     `json:"user_id"`
	Kind         string     `json:"kind"`
	MimeType     string     `json:"mime_type"`
	SizeBytes    int64      `json:"size_bytes"`
	OriginalName string     `json:"original_name"`
	OriginalKey  string     `json:"original_key"`
	ThumbKey     *string    `json:"thumb_key"`
	TakenAt      *time.Time `json:"taken_at"`
	CreatedAt    time.Time  `json:"created_at"`
	Caption      string     `json:"caption"`
	Lat          *float64   `json:"lat"`
	Lng          *float64   `json:"lng"`
}

// objectCopier copies files from Viagem's bucket into the Albums bucket.
type objectCopier interface {
	// SourceSize is the size of a file in Viagem's bucket (an error when it isn't there).
	SourceSize(ctx context.Context, key string) (int64, error)
	// Copy puts a Viagem file at dstKey in the Albums bucket, unless it is already there with the
	// same size.
	Copy(ctx context.Context, srcKey, dstKey, contentType string) error
}

type importReport struct {
	People, Matched                                 int
	Unmatched                                       []string // Viagem user ids without an account
	Blocking                                        []string // those of them with photos, likes or comments, which would be lost
	Photos, Videos, Skipped, Missing, Already       int
	Bytes                                           int64
	Captions, Located, Likes, Comments, CommentsCut int
	Places, Days, Stops, Stays, Guests              int
	Failed                                          []string // media ids that failed to import
}

func (r importReport) log(log *slog.Logger, apply bool) {
	log.Info("viagem import", "apply", apply, "people", r.People, "with_account", r.Matched, "without_account", strings.Join(r.Unmatched, ","), "without_account_with_content", strings.Join(r.Blocking, ","),
		"photos", r.Photos, "videos", r.Videos, "gb", fmt.Sprintf("%.1f", float64(r.Bytes)/1e9), "already_in_albums", r.Already,
		"skipped_unknown_type", r.Skipped, "missing_in_bucket", r.Missing, "captions", r.Captions, "with_location", r.Located,
		"likes", r.Likes, "comments", r.Comments, "comments_shortened", r.CommentsCut,
		"places", r.Places, "days", r.Days, "stops", r.Stops, "stays", r.Stays, "stay_guests", r.Guests, "failed", strings.Join(r.Failed, ","))
}

func (a *App) importViagem(ctx context.Context, exp viagemExport, known []knownAccount, cp objectCopier, ownerEmail string, apply bool) (importReport, error) {
	var rep importReport
	rep.People = len(exp.Users)

	// People: Viagem id → account, by email, then the whole account by id.
	idByEmail := map[string]string{}
	for _, k := range known {
		idByEmail[strings.ToLower(strings.TrimSpace(k.Email))] = k.ID
	}
	fetch := func(email string) (*Account, error) {
		id := idByEmail[strings.ToLower(strings.TrimSpace(email))]
		if id == "" {
			return nil, nil
		}
		return a.accounts.ByID(ctx, id)
	}
	account := map[string]Account{} // Viagem user id → account
	for _, u := range exp.Users {
		acc, err := fetch(u.Email)
		if err != nil {
			return rep, err
		}
		if acc != nil {
			account[u.ID] = *acc
			rep.Matched++
		} else {
			rep.Unmatched = append(rep.Unmatched, u.ID)
		}
	}
	ownerAcc, err := fetch(ownerEmail)
	if err != nil {
		return rep, err
	}
	if ownerAcc == nil {
		return rep, errors.New("IMPORT_OWNER_EMAIL has no account")
	}
	owner := *ownerAcc

	// What comes: photos and videos of known types whose sender has an account.
	var todo []viagemMedia
	for _, m := range exp.Media {
		if _, known := mediaTypes[strings.ToLower(m.MimeType)]; !known || account[m.UserID].ID == "" {
			rep.Skipped++
			continue
		}
		todo = append(todo, m)
		rep.Bytes += m.SizeBytes
		if mediaTypes[strings.ToLower(m.MimeType)].kind == "video" {
			rep.Videos++
		} else {
			rep.Photos++
		}
		if strings.TrimSpace(m.Caption) != "" {
			rep.Captions++
		}
		if m.Lat != nil && m.Lng != nil {
			rep.Located++
		}
	}
	coming := map[string]bool{}
	for _, m := range todo {
		coming[m.ID] = true
	}
	for _, l := range exp.Likes {
		if coming[l.MediaID] && account[l.UserID].ID != "" {
			rep.Likes++
		}
	}
	for _, c := range exp.Comments {
		if coming[c.MediaID] && account[c.UserID].ID != "" && strings.TrimSpace(c.Body) != "" {
			rep.Comments++
			if utf8.RuneCountInString(strings.TrimSpace(c.Body)) > maxCommentRunes {
				rep.CommentsCut++
			}
		}
	}
	// People without an account only block the import when something of theirs would be lost.
	// Someone who never posted, liked or commented is just left out (they can join with the code).
	has := map[string]bool{}
	for _, m := range exp.Media {
		has[m.UserID] = true
	}
	for _, l := range exp.Likes {
		has[l.UserID] = true
	}
	for _, c := range exp.Comments {
		has[c.UserID] = true
	}
	for _, id := range rep.Unmatched {
		if has[id] {
			rep.Blocking = append(rep.Blocking, id)
		}
	}

	countRoteiro(exp.Roteiro, account, &rep)

	already, err := a.existingMedia(ctx, todo)
	if err != nil {
		return rep, err
	}
	rep.Already = len(already)

	if !apply {
		// Check every original is in Viagem's bucket.
		var mu sync.Mutex
		eachParallel(todo, 8, func(m viagemMedia) {
			if _, err := cp.SourceSize(ctx, m.OriginalKey); err != nil {
				mu.Lock()
				rep.Missing++
				mu.Unlock()
			}
		})
		return rep, nil
	}
	if len(rep.Blocking) > 0 {
		return rep, fmt.Errorf("%d Viagem people without an account have photos, likes or comments: nothing imported", len(rep.Blocking))
	}

	// The album, its owner and everyone from Viagem as members.
	userID := map[string]string{} // Viagem user id → Albums user id
	for vid, acc := range account {
		id, err := a.linkUser(ctx, acc)
		if err != nil {
			return rep, err
		}
		userID[vid] = id
	}
	ownerID, err := a.linkUser(ctx, owner)
	if err != nil {
		return rep, err
	}
	code, err := newInviteCode()
	if err != nil {
		return rep, err
	}
	if _, err := a.db.Exec(ctx, `INSERT INTO albums (id, kind, title, place, starts_on, ends_on, invite_code, created_by)
		VALUES ($1, 'trip', $2, $3, $4, $5, $6, $7) ON CONFLICT (id) DO NOTHING`,
		viagemAlbumID, viagemTitle, viagemPlace, viagemStarts, viagemEnds, code, ownerID); err != nil {
		return rep, err
	}
	if _, err := a.db.Exec(ctx, `INSERT INTO album_members (album_id, user_id, role) VALUES ($1, $2, 'owner') ON CONFLICT DO NOTHING`, viagemAlbumID, ownerID); err != nil {
		return rep, err
	}
	for _, id := range userID {
		if _, err := a.db.Exec(ctx, `INSERT INTO album_members (album_id, user_id, role) VALUES ($1, $2, 'member') ON CONFLICT DO NOTHING`, viagemAlbumID, id); err != nil {
			return rep, err
		}
	}

	// Files first, then the row: the worker never sees a row without its file.
	var mu sync.Mutex
	eachParallel(todo, 4, func(m viagemMedia) {
		if already[m.ID] {
			return
		}
		if err := a.importOne(ctx, cp, m, userID[m.UserID]); err != nil {
			a.log.Warn("viagem import: media failed", "media", m.ID, "err", err)
			mu.Lock()
			rep.Failed = append(rep.Failed, m.ID)
			mu.Unlock()
		}
	})

	for _, l := range exp.Likes {
		if !coming[l.MediaID] || userID[l.UserID] == "" {
			continue
		}
		if _, err := a.db.Exec(ctx, `INSERT INTO media_likes (media_id, user_id, created_at)
			SELECT $1, $2, $3 WHERE EXISTS (SELECT 1 FROM media WHERE id = $1) ON CONFLICT DO NOTHING`, l.MediaID, userID[l.UserID], l.CreatedAt); err != nil {
			return rep, err
		}
	}
	for _, c := range exp.Comments {
		body := strings.TrimSpace(c.Body)
		if !coming[c.MediaID] || userID[c.UserID] == "" || body == "" {
			continue
		}
		if utf8.RuneCountInString(body) > maxCommentRunes {
			body = string([]rune(body)[:maxCommentRunes-1]) + "…"
		}
		if _, err := a.db.Exec(ctx, `INSERT INTO media_comments (id, media_id, author_id, body, created_at)
			SELECT $1, $2, $3, $4, $5 WHERE EXISTS (SELECT 1 FROM media WHERE id = $2) ON CONFLICT DO NOTHING`, c.ID, c.MediaID, userID[c.UserID], body, c.CreatedAt); err != nil {
			return rep, err
		}
	}
	if err := a.importRoteiro(ctx, exp.Roteiro, userID); err != nil {
		return rep, fmt.Errorf("roteiro: %w", err)
	}
	a.wakeWorker("photo")
	a.wakeWorker("video")
	if len(rep.Failed) > 0 {
		return rep, fmt.Errorf("%d files failed; run it again to retry them", len(rep.Failed))
	}
	return rep, nil
}

// importOne copies one photo or video (and Viagem's thumbnail, as the preview) and adds its row.
func (a *App) importOne(ctx context.Context, cp objectCopier, m viagemMedia, uploader string) error {
	ctype := strings.ToLower(m.MimeType)
	t := mediaTypes[ctype]
	key := fmt.Sprintf("originals/%s/%s.%s", viagemAlbumID, m.ID, t.ext)
	if err := cp.Copy(ctx, m.OriginalKey, key, ctype); err != nil {
		return fmt.Errorf("original: %w", err)
	}
	preview := ""
	if m.ThumbKey != nil && *m.ThumbKey != "" {
		ext := strings.ToLower(strings.TrimPrefix(path.Ext(*m.ThumbKey), "."))
		if pt := map[string]string{"webp": "image/webp", "jpg": "image/jpeg", "jpeg": "image/jpeg"}[ext]; pt != "" {
			preview = derivedBase(viagemAlbumID, m.ID) + "preview." + ext
			if err := cp.Copy(ctx, *m.ThumbKey, preview, pt); err != nil {
				// The preview only helps while processing: carry on without it.
				a.log.Warn("viagem import: no preview", "media", m.ID, "err", err)
				preview = ""
			}
		}
	}
	name := m.OriginalName
	if utf8.RuneCountInString(name) > 200 {
		name = string([]rune(name)[:200])
	}
	caption := strings.TrimSpace(m.Caption)
	if utf8.RuneCountInString(caption) > maxCaptionRunes {
		caption = string([]rune(caption)[:maxCaptionRunes])
	}
	lat, lng := m.Lat, m.Lng
	if lat == nil || lng == nil {
		lat, lng = nil, nil
	}
	_, err := a.db.Exec(ctx, `INSERT INTO media (id, album_id, uploader_id, kind, content_type, size_bytes, original_name, taken_at,
			object_key, status, created_at, ready_at, preview_key, caption, lat, lng)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, 'ready', $10, $10, $11, $12, $13, $14) ON CONFLICT (id) DO NOTHING`,
		m.ID, viagemAlbumID, uploader, t.kind, ctype, m.SizeBytes, name, m.TakenAt, key, m.CreatedAt, preview, caption, lat, lng)
	return err
}

func (a *App) existingMedia(ctx context.Context, items []viagemMedia) (map[string]bool, error) {
	ids := make([]string, len(items))
	for i, m := range items {
		ids[i] = m.ID
	}
	rows, err := a.db.Query(ctx, `SELECT id FROM media WHERE id = ANY($1::uuid[])`, ids)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]bool{}
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		out[id] = true
	}
	return out, rows.Err()
}

func eachParallel[T any](items []T, n int, f func(T)) {
	ch := make(chan T)
	var wg sync.WaitGroup
	for range n {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for it := range ch {
				f(it)
			}
		}()
	}
	for _, it := range items {
		ch <- it
	}
	close(ch)
	wg.Wait()
}

// s3Copier copies between two buckets. In the same account (same endpoint) it first tries to copy
// inside R2 with the Albums key, which needs read access to Viagem's bucket; once that fails, it
// streams every file through here (R2 doesn't charge for reads), a few MB at a time.
type s3Copier struct {
	src, dst             *minio.Core
	srcBucket, dstBucket string
	sameAccount          bool
	log                  *slog.Logger

	mu         sync.Mutex
	noInR2Copy bool
}

func (c *s3Copier) SourceSize(ctx context.Context, key string) (int64, error) {
	info, err := c.src.StatObject(ctx, c.srcBucket, key, minio.StatObjectOptions{})
	return info.Size, err
}

func (c *s3Copier) Copy(ctx context.Context, srcKey, dstKey, contentType string) error {
	size, err := c.SourceSize(ctx, srcKey)
	if err != nil {
		return err
	}
	if info, err := c.dst.StatObject(ctx, c.dstBucket, dstKey, minio.StatObjectOptions{}); err == nil && info.Size == size {
		return nil
	}
	c.mu.Lock()
	tryInR2 := c.sameAccount && !c.noInR2Copy && size < 5<<30
	c.mu.Unlock()
	if tryInR2 {
		_, err := c.dst.CopyObject(ctx, c.srcBucket, srcKey, c.dstBucket, dstKey, map[string]string{"Content-Type": contentType},
			minio.CopySrcOptions{}, minio.PutObjectOptions{})
		if err == nil {
			return nil
		}
		c.mu.Lock()
		if !c.noInR2Copy {
			c.log.Warn("viagem import: can't copy inside R2 (the key needs both buckets); streaming every file instead", "err", err)
		}
		c.noInR2Copy = true
		c.mu.Unlock()
	}
	obj, err := c.src.Client.GetObject(ctx, c.srcBucket, srcKey, minio.GetObjectOptions{})
	if err != nil {
		return err
	}
	defer obj.Close()
	// 16 MiB parts, two at a time: about 32 MB of memory per file being copied.
	_, err = c.dst.Client.PutObject(ctx, c.dstBucket, dstKey, io.Reader(obj), size,
		minio.PutObjectOptions{ContentType: contentType, PartSize: 16 << 20, NumThreads: 2})
	return err
}

// runImportViagem is "albums import-viagem".
func runImportViagem(log *slog.Logger) error {
	cfg, err := loadConfig()
	if err != nil {
		return err
	}
	exportFile, accountsFile, srcBucket, ownerEmail := os.Getenv("VIAGEM_EXPORT"), os.Getenv("VIAGEM_ACCOUNTS"), os.Getenv("VIAGEM_S3_BUCKET"), os.Getenv("IMPORT_OWNER_EMAIL")
	if exportFile == "" || accountsFile == "" || srcBucket == "" || ownerEmail == "" {
		return errors.New("VIAGEM_EXPORT, VIAGEM_ACCOUNTS, VIAGEM_S3_BUCKET and IMPORT_OWNER_EMAIL are required")
	}
	apply := os.Getenv("IMPORT_APPLY") == "true"
	raw, err := os.ReadFile(exportFile)
	if err != nil {
		return err
	}
	var exp viagemExport
	if err := json.Unmarshal(raw, &exp); err != nil {
		return fmt.Errorf("read %s: %w", exportFile, err)
	}
	var known []knownAccount
	if raw, err = os.ReadFile(accountsFile); err != nil {
		return err
	}
	if err := json.Unmarshal(raw, &known); err != nil {
		return fmt.Errorf("read %s: %w", accountsFile, err)
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	db, err := connectDB(ctx, cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer db.Close()
	if err := migrate(ctx, db, log); err != nil {
		return err
	}
	store, err := newS3Store(ctx, cfg)
	if err != nil {
		return err
	}
	srcEndpoint, srcKey, srcSecret := env("VIAGEM_S3_ENDPOINT", cfg.S3Endpoint), env("VIAGEM_S3_ACCESS_KEY", cfg.S3AccessKey), env("VIAGEM_S3_SECRET_KEY", cfg.S3SecretKey)
	src, err := minio.NewCore(srcEndpoint, &minio.Options{Creds: credentials.NewStaticV4(srcKey, srcSecret, ""), Secure: cfg.S3UseSSL, Region: cfg.S3Region})
	if err != nil {
		return err
	}
	cp := &s3Copier{src: src, dst: store.core, srcBucket: srcBucket, dstBucket: cfg.S3Bucket, sameAccount: srcEndpoint == cfg.S3Endpoint, log: log}

	app := &App{cfg: cfg, db: db, store: store, accounts: newAccountsClient(cfg.AccountsURL, cfg.AccountsToken), log: log}
	start := time.Now()
	rep, err := app.importViagem(ctx, exp, known, cp, ownerEmail, apply)
	rep.log(log, apply)
	log.Info("viagem import finished", "took", time.Since(start).Round(time.Second).String())
	return err
}
