// Command api is the Albums HTTP API, used by the Android apps (and later the website).
package main

import (
	"context"
	"embed"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed migrations/*.sql
var migrationsFS embed.FS

type Config struct {
	Addr        string
	DatabaseURL string
	// The account service's internal API (accounts.go) and the token both sides share.
	AccountsURL   string
	AccountsToken string
	// Web pages allowed to change data with the session cookie (none yet: the apps send the
	// session as a bearer token and no Origin).
	AllowedOrigins []string
	// The bucket for photos and videos (storage.go): Cloudflare R2 in production.
	S3Endpoint     string
	S3AccessKey    string
	S3SecretKey    string
	S3Bucket       string
	S3UseSSL       bool
	S3Region       string
	S3CreateBucket bool
	// ProcessMedia runs the media worker in this process: "auto" (when libvips and ffmpeg are
	// installed, as in the Docker image), "on" or "off".
	ProcessMedia string
	// WorkerOnly runs just the media worker, no HTTP (local development: the worker in Docker
	// next to an API running on the Mac without libvips and ffmpeg).
	WorkerOnly bool
	// How many photos and videos the worker processes at once (two lanes, see startWorkers).
	PhotoWorkers int
	VideoWorkers int
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func envInt(key string, def int) int {
	if n, err := strconv.Atoi(os.Getenv(key)); err == nil && n >= 1 {
		return n
	}
	return def
}

func list(s string) []string {
	var out []string
	for _, p := range strings.Split(s, ",") {
		if p = strings.TrimSpace(p); p != "" {
			out = append(out, p)
		}
	}
	return out
}

func loadConfig() (Config, error) {
	c := Config{
		Addr:           env("ADDR", ":8080"),
		DatabaseURL:    os.Getenv("DATABASE_URL"),
		AccountsURL:    os.Getenv("ACCOUNTS_INTERNAL_URL"),
		AccountsToken:  os.Getenv("ACCOUNTS_TOKEN"),
		AllowedOrigins: list(os.Getenv("ALLOWED_ORIGINS")),
		S3Endpoint:     os.Getenv("S3_ENDPOINT"),
		S3AccessKey:    os.Getenv("S3_ACCESS_KEY"),
		S3SecretKey:    os.Getenv("S3_SECRET_KEY"),
		S3Bucket:       env("S3_BUCKET", "albums"),
		S3UseSSL:       env("S3_USE_SSL", "true") == "true",
		S3Region:       env("S3_REGION", "auto"),
		S3CreateBucket: env("S3_CREATE_BUCKET", "false") == "true",
		ProcessMedia:   env("PROCESS_MEDIA", "auto"),
		WorkerOnly:     env("WORKER_ONLY", "false") == "true",
		PhotoWorkers:   envInt("PHOTO_WORKERS", 2),
		VideoWorkers:   envInt("VIDEO_WORKERS", 1),
	}
	if c.DatabaseURL == "" {
		return c, errors.New("DATABASE_URL is required")
	}
	if (c.AccountsURL == "" || c.AccountsToken == "") && !c.WorkerOnly {
		return c, errors.New("ACCOUNTS_INTERNAL_URL and ACCOUNTS_TOKEN are required")
	}
	if c.S3Endpoint == "" || c.S3AccessKey == "" || c.S3SecretKey == "" {
		return c, errors.New("S3_ENDPOINT, S3_ACCESS_KEY and S3_SECRET_KEY are required")
	}
	return c, nil
}

type App struct {
	cfg      Config
	db       *pgxpool.Pool
	store    Store
	proc     Processor
	wake     map[string]chan struct{} // per media kind: wakes the worker's loops
	accounts Accounts
	links    linked
	places   PlaceFinder
	pusher   Pusher
	log      *slog.Logger
}

func main() {
	log := slog.New(slog.NewTextHandler(os.Stdout, nil))
	cmd := run
	if len(os.Args) > 1 && os.Args[1] == "import-viagem" {
		cmd = runImportViagem // a one-off, see import_viagem.go
	}
	if len(os.Args) > 1 && os.Args[1] == "put-app" {
		cmd = runPutApp // a new APK into the bucket, see release.go
	}
	if err := cmd(log); err != nil {
		log.Error("fatal", "err", err)
		os.Exit(1)
	}
}

func run(log *slog.Logger) error {
	cfg, err := loadConfig()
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
	if err := migrate(ctx, db, log); err != nil {
		return fmt.Errorf("migrate: %w", err)
	}

	store, err := newS3Store(ctx, cfg)
	if err != nil {
		return fmt.Errorf("storage: %w", err)
	}

	// A release.json that doesn't read stops the start, not the first app that asks.
	if _, err := loadReleases(); err != nil {
		return err
	}
	app := &App{cfg: cfg, db: db, store: store, accounts: newAccountsClient(cfg.AccountsURL, cfg.AccountsToken), places: newPhoton(), log: log}
	process := cfg.ProcessMedia == "on" || cfg.WorkerOnly || (cfg.ProcessMedia == "auto" && mediaToolsAvailable())
	if process {
		app.proc = toolProcessor{}
		app.startWorkers(ctx, cfg.PhotoWorkers, cfg.VideoWorkers)
	} else {
		log.Info("media worker off: photos and videos wait, unprocessed, until a worker runs (see docker-compose.dev.yml)")
	}
	if cfg.WorkerOnly {
		<-ctx.Done()
		return nil
	}
	go app.cleanStaleUploads(ctx)
	if p, err := newAPNs(); err != nil {
		return err
	} else if p != nil {
		app.pusher = p
		go app.pushLoop(ctx)
		log.Info("push notifications on")
	}
	srv := &http.Server{Addr: cfg.Addr, Handler: app.routes(), ReadHeaderTimeout: 10 * time.Second}
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		_ = srv.Shutdown(shutdown)
	}()
	log.Info("listening", "addr", cfg.Addr)
	if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}

func connectDB(ctx context.Context, url string) (*pgxpool.Pool, error) {
	var lastErr error
	for i := 0; i < 30; i++ {
		db, err := pgxpool.New(ctx, url)
		if err == nil {
			if err = db.Ping(ctx); err == nil {
				return db, nil
			}
			db.Close()
		}
		lastErr = err
		time.Sleep(time.Second)
	}
	return nil, fmt.Errorf("connect to database: %w", lastErr)
}

// migrate applies every embedded migrations/*.sql file not yet recorded, in name order.
// Files already on main are never edited: a change is a new numbered file.
func migrate(ctx context.Context, db *pgxpool.Pool, log *slog.Logger) error {
	if _, err := db.Exec(ctx, `CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())`); err != nil {
		return err
	}
	entries, err := migrationsFS.ReadDir("migrations")
	if err != nil {
		return err
	}
	names := make([]string, 0, len(entries))
	for _, e := range entries {
		names = append(names, e.Name())
	}
	sort.Strings(names)
	for _, name := range names {
		var exists bool
		if err := db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM schema_migrations WHERE name = $1)`, name).Scan(&exists); err != nil {
			return err
		}
		if exists {
			continue
		}
		sql, err := migrationsFS.ReadFile("migrations/" + name)
		if err != nil {
			return err
		}
		tx, err := db.Begin(ctx)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, string(sql)); err != nil {
			_ = tx.Rollback(ctx)
			return fmt.Errorf("%s: %w", name, err)
		}
		if _, err := tx.Exec(ctx, `INSERT INTO schema_migrations (name) VALUES ($1)`, name); err != nil {
			_ = tx.Rollback(ctx)
			return err
		}
		if err := tx.Commit(ctx); err != nil {
			return err
		}
		log.Info("migration applied", "name", name)
	}
	return nil
}

func (a *App) routes() http.Handler {
	r := chi.NewRouter()
	r.Use(middleware.RealIP, middleware.Recoverer)

	r.Route("/api", func(r chi.Router) {
		// JSON shrinks about 7× with gzip (a feed page of 100 is 93 KB, 13 KB compressed); the apps'
		// HTTP clients ask for it and unpack it by themselves.
		r.Use(middleware.Logger, a.checkOrigin, middleware.Compress(5, "application/json"))
		r.Get("/health", func(w http.ResponseWriter, r *http.Request) { writeJSON(w, 200, map[string]string{"ok": "true"}) })
		r.Post("/session/forget", a.handleForgetSession)
		r.Get("/app/release", a.handleAppRelease)
		r.Get("/app/android/{file}", a.handleAppFile)

		r.Group(func(r chi.Router) {
			r.Use(a.requireUser)
			r.Get("/me", a.handleMe)
			r.Post("/me/devices", a.handleAddDevice)
			r.Delete("/me/devices/{token}", a.handleRemoveDevice)
			r.Post("/me/sync", a.handleSyncMe)

			r.Get("/albums", a.handleListAlbums)
			r.Get("/albums/waiting", a.handleWaiting)
			r.Post("/albums", a.handleCreateAlbum)
			r.Get("/albums/{id}", a.handleGetAlbum)
			r.Patch("/albums/{id}", a.handleUpdateAlbum)
			r.Delete("/albums/{id}", a.handleDeleteAlbum)
			r.Post("/albums/{id}/invite-code", a.handleNewInviteCode)

			r.Get("/albums/{id}/members", a.handleListMembers)
			r.Delete("/albums/{id}/members/{userId}", a.handleRemoveMember)
			r.Get("/albums/{id}/invites", a.handleListWaiting)
			r.Post("/albums/{id}/invites", a.handleInvite)
			r.Delete("/albums/{id}/invites/{userId}", a.handleCancelInvite)
			r.Post("/albums/{id}/requests/{userId}/approve", a.handleApproveRequest)
			r.Delete("/albums/{id}/requests/{userId}", a.handleDeclineRequest)
			r.Post("/albums/{id}/invite/accept", a.handleAcceptInvite)
			r.Post("/albums/{id}/invite/decline", a.handleDeclineInvite)
			r.Delete("/albums/{id}/request", a.handleWithdrawRequest)

			r.Get("/feed", a.handleFeed)
			r.Get("/albums/{id}/media", a.handleListMedia)
			r.Post("/albums/{id}/media", a.handleStartUpload)
			r.Get("/media/{id}", a.handleGetMedia)
			r.Patch("/media/{id}", a.handleUpdateMedia)
			r.Delete("/media/{id}", a.handleDeleteMedia)
			r.Post("/media/{id}/parts", a.handlePartURLs)
			r.Post("/media/{id}/complete", a.handleCompleteUpload)
			r.Put("/media/{id}/preview", a.handleUploadPreview)
			r.Put("/media/{id}/like", a.handleLike)
			r.Delete("/media/{id}/like", a.handleUnlike)
			r.Get("/media/{id}/likes", a.handleListLikes)
			r.Get("/media/{id}/comments", a.handleListComments)
			r.Post("/media/{id}/comments", a.handleAddComment)
			r.Delete("/comments/{id}", a.handleDeleteComment)
			r.Put("/albums/{id}/cover", a.handleSetCover)
			r.Delete("/albums/{id}/cover", a.handleClearCover)
			r.Get("/notifications", a.handleListNotifications)
			r.Get("/notifications/unread", a.handleUnreadNotifications)
			r.Post("/notifications/read", a.handleReadNotifications)

			r.Get("/albums/{id}/roteiro", a.handleGetRoteiro)
			r.Post("/albums/{id}/roteiro/places", a.handleAddPlace)
			r.Patch("/albums/{id}/roteiro/places/{placeId}", a.handleUpdatePlace)
			r.Delete("/albums/{id}/roteiro/places/{placeId}", a.handleDeletePlace)
			r.Post("/albums/{id}/roteiro/places/{placeId}/photos", a.handleAddPlacePhoto)
			r.Delete("/albums/{id}/roteiro/places/{placeId}/photos/{mediaId}", a.handleRemovePlacePhoto)
			r.Post("/albums/{id}/roteiro/places/{placeId}/images", a.handleAddPlaceImage)
			r.Delete("/albums/{id}/roteiro/places/{placeId}/images/{imageId}", a.handleDeletePlaceImage)
			r.Put("/albums/{id}/roteiro/days/{day}", a.handlePutDay)
			r.Post("/albums/{id}/roteiro/stops/{stopId}/visited", a.handleVisited)
			r.Post("/albums/{id}/roteiro/stays", a.handleAddStay)
			r.Patch("/albums/{id}/roteiro/stays/{stayId}", a.handleUpdateStay)
			r.Delete("/albums/{id}/roteiro/stays/{stayId}", a.handleDeleteStay)
			r.Get("/places", a.handleSearchPlaces)
			r.Post("/places/from-link", a.handlePlaceFromLink)

			r.Get("/invites/{code}", a.handleInvitePreview)
			r.Post("/invites/{code}/join", a.handleJoin)
		})
		r.NotFound(func(w http.ResponseWriter, r *http.Request) { writeError(w, 404, "Não encontrado.") })
		r.MethodNotAllowed(func(w http.ResponseWriter, r *http.Request) { writeError(w, 405, "Método não permitido.") })
	})
	return r
}
