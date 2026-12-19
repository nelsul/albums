package main

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"strings"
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
