package main

import (
	"context"
	_ "embed"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/go-chi/chi/v5"
)

// The newest build of each app that people can install: release.json, changed with every release
// (after the APK is where its url says and the TestFlight build is processed: an app older than
// `build` shows a notice that sends people there).
//
//go:embed release.json
var releaseJSON []byte

// AppRelease is one app's newest build. Build is what the apps compare with their own (Android's
// versionCode, iOS's CFBundleVersion); Version is what people read.
type AppRelease struct {
	Version string `json:"version"`
	Build   int    `json:"build"`
	// URL is where to get it: the APK itself on Android, the app's page in TestFlight on iOS.
	URL string `json:"url"`
}

// Releases is what GET /api/app/release answers.
type Releases struct {
	Android AppRelease `json:"android"`
	IOS     AppRelease `json:"ios"`
}

// loadReleases reads release.json, or APP_RELEASE (the same JSON) when it's set: a way to see the
// apps' notice on the local stack without a release.
func loadReleases() (Releases, error) {
	raw := releaseJSON
	if s := os.Getenv("APP_RELEASE"); s != "" {
		raw = []byte(s)
	}
	var r Releases
	if err := json.Unmarshal(raw, &r); err != nil {
		return r, fmt.Errorf("release.json: %w", err)
	}
	for name, a := range map[string]AppRelease{"android": r.Android, "ios": r.IOS} {
		if a.Version == "" || a.Build < 1 || !strings.HasPrefix(a.URL, "https://") {
			return r, fmt.Errorf("release.json: %s needs a version, a build and an https url", name)
		}
	}
	return r, nil
}

// handleAppRelease says which build of each app is the newest. No session needed: nothing in it is
// anyone's, and the welcome screen may ask too.
func (a *App) handleAppRelease(w http.ResponseWriter, r *http.Request) {
	rel, err := loadReleases()
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, rel)
}

// The Android app isn't in a store: its APK lives in the bucket, under apps/, by the name it was
// built with. Nothing else is stored there or served from there.
const appsPrefix = "apps/"

var appFile = regexp.MustCompile(`^Albums-[0-9]+\.[0-9]+\.[0-9]+-android\.apk$`)

// handleAppFile sends whoever asks for an APK to the file in the bucket, through a signed address
// (the bucket isn't public). No session: the app's notice hands this address to the browser, which
// has none, and the APK is the same for everyone.
func (a *App) handleAppFile(w http.ResponseWriter, r *http.Request) {
	name := chi.URLParam(r, "file")
	key := appsPrefix + name
	if !appFile.MatchString(name) {
		writeError(w, 404, "Arquivo não encontrado.")
		return
	}
	if _, err := a.store.Size(r.Context(), key); err != nil {
		writeError(w, 404, "Arquivo não encontrado.")
		return
	}
	url, err := a.store.GetURL(r.Context(), key)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	http.Redirect(w, r, url, http.StatusFound)
}

// runPutApp is `albums put-app <file>`: it puts an APK in the bucket, where GET
// /api/app/android/<its name> finds it. It runs on the server, which has the bucket's keys
// (android/README.md), before release.json names that version.
func runPutApp(log *slog.Logger) error {
	if len(os.Args) != 3 {
		return fmt.Errorf("usage: albums put-app <Albums-x.y.z-android.apk>")
	}
	path := os.Args[2]
	name := filepath.Base(path)
	if !appFile.MatchString(name) {
		return fmt.Errorf("put-app: %q isn't named Albums-x.y.z-android.apk", name)
	}
	cfg, err := loadConfig()
	if err != nil {
		return err
	}
	ctx := context.Background()
	store, err := newS3Store(ctx, cfg)
	if err != nil {
		return fmt.Errorf("storage: %w", err)
	}
	if err := store.PutFile(ctx, appsPrefix+name, path, "application/vnd.android.package-archive"); err != nil {
		return fmt.Errorf("put-app: %w", err)
	}
	size, err := store.Size(ctx, appsPrefix+name)
	if err != nil {
		return fmt.Errorf("put-app: stored, but can't be read back: %w", err)
	}
	log.Info("app stored", "key", appsPrefix+name, "bytes", size)
	return nil
}
