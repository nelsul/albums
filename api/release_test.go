package main

import "testing"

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
