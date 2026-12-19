package main

import (
	"net/http/httptest"
	"testing"
)

// The apps ask which build is the newest without a session, and get the file's (or the override's).
func TestAppRelease(t *testing.T) {
	ta := newTestApp(t)
	var rel Releases
	if code := ta.anonymous().do("GET", "/api/app/release", nil, &rel); code != 200 {
		t.Fatalf("release: %d", code)
	}
	if rel.Android.Build < 1 || rel.Android.Version == "" || rel.IOS.Build < 1 || rel.IOS.Version == "" {
		t.Fatalf("release.json: %+v", rel)
	}
	t.Setenv("APP_RELEASE", `{"android":{"version":"9.9.9","build":999,"url":"https://example.test/a.apk"},"ios":{"version":"9.9.8","build":998,"url":"https://example.test/tf"}}`)
	if code := ta.anonymous().do("GET", "/api/app/release", nil, &rel); code != 200 || rel.Android.Build != 999 || rel.Android.URL != "https://example.test/a.apk" || rel.IOS.Version != "9.9.8" {
		t.Fatalf("override: %d %+v", code, rel)
	}
	// One that can't be used answers an error instead of sending people nowhere.
	t.Setenv("APP_RELEASE", `{"android":{"version":"1","build":1,"url":"http://example.test/a.apk"},"ios":{"version":"1","build":1,"url":"https://example.test"}}`)
	if code := ta.anonymous().do("GET", "/api/app/release", nil, nil); code != 500 {
		t.Fatalf("bad release: %d", code)
	}
}

// An APK is found by its name only, once it's in the bucket, and whoever asks is sent to it there.
func TestAppFile(t *testing.T) {
	ta := newTestApp(t)
	c := ta.anonymous()
	if code := c.do("GET", "/api/app/android/Albums-0.2.3-android.apk", nil, nil); code != 404 {
		t.Fatalf("before it's stored: %d", code)
	}
	ta.store.mu.Lock()
	ta.store.objects["apps/Albums-0.2.3-android.apk"] = 29_000_000
	ta.store.objects["apps/notes.txt"] = 10
	ta.store.mu.Unlock()
	req := httptest.NewRequest("GET", "/api/app/android/Albums-0.2.3-android.apk", nil)
	rec := httptest.NewRecorder()
	ta.h.ServeHTTP(rec, req)
	if rec.Code != 302 || rec.Header().Get("Location") != "https://bucket.test/apps/Albums-0.2.3-android.apk?signed" {
		t.Fatalf("stored: %d %q", rec.Code, rec.Header().Get("Location"))
	}
	// Nothing but an APK by its name: not another file of the folder, not a way out of it.
	for _, name := range []string{"notes.txt", "Albums-0.2.3-android.apk.txt", "..%2Foriginals%2Fx", "Albums-latest-android.apk"} {
		if code := c.do("GET", "/api/app/android/"+name, nil, nil); code != 404 {
			t.Fatalf("%s: %d", name, code)
		}
	}
}
