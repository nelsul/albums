package main

import (
	"context"
	"strings"
	"sync"
	"testing"
)

type fakePusher struct {
	mu   sync.Mutex
	sent []PushMessage
	to   []Device
	gone string
}

func (f *fakePusher) Push(_ context.Context, d Device, m PushMessage) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if d.Token == f.gone {
		return errGoneDevice
	}
	f.sent = append(f.sent, m)
	f.to = append(f.to, d)
	return nil
}

func TestPush(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	fp := &fakePusher{gone: "old-token-of-ana"}
	ta.App.pusher = fp
	al := newSharedAlbum(t, ta)
	ana, bruno := ta.as("ana"), ta.as("bruno")
	ctx := context.Background()

	if code := ana.do("POST", "/api/me/devices", map[string]any{"token": "x", "platform": "ios", "app": "com.nelsul.albums"}, nil); code != 400 {
		t.Fatalf("short token: %d", code)
	}
	for _, tok := range []string{"token-of-ana-iphone", "old-token-of-ana"} {
		if code := ana.do("POST", "/api/me/devices", map[string]any{"token": tok, "platform": "ios", "app": "com.nelsul.albums"}, nil); code != 204 {
			t.Fatalf("register: %d", code)
		}
	}
	ta.pushPending(ctx) // what joining produced so far
	fp.sent, fp.to = nil, nil

	// Bruno likes Ana's photo: one push to Ana's phone, with the in-app text and the photo.
	md := upload(t, ta, "ana", al, 1000, nil)
	ta.pushPending(ctx)
	fp.sent, fp.to = nil, nil
	bruno.do("PUT", "/api/media/"+md.ID+"/like", nil, nil)
	ta.pushPending(ctx)
	if len(fp.sent) != 1 || !strings.Contains(fp.sent[0].Body, "curtiu sua foto") || fp.sent[0].MediaID != md.ID || fp.to[0].App != "com.nelsul.albums" || fp.sent[0].Badge < 1 {
		t.Fatalf("push: %+v %+v", fp.sent, fp.to)
	}
	// Pushed once only; the dead token was dropped.
	ta.pushPending(ctx)
	if len(fp.sent) != 1 {
		t.Fatalf("pushed twice: %d", len(fp.sent))
	}
	var n int
	ta.db.QueryRow(ctx, `SELECT count(*) FROM device_tokens`).Scan(&n)
	if n != 1 {
		t.Fatalf("tokens: %d", n)
	}
	// Signing out removes the phone.
	if code := ana.do("DELETE", "/api/me/devices/token-of-ana-iphone", nil, nil); code != 204 {
		t.Fatalf("remove: %d", code)
	}
	ta.db.QueryRow(ctx, `SELECT count(*) FROM device_tokens`).Scan(&n)
	if n != 0 {
		t.Fatalf("tokens after remove: %d", n)
	}
}
