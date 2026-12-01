package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// raw sends a body that isn't JSON (a cover photo).
func (c *client) raw(method, path, contentType string, body []byte) int {
	c.t.Helper()
	req := httptest.NewRequest(method, path, strings.NewReader(string(body)))
	req.Header.Set("Content-Type", contentType)
	req.Header.Set("Authorization", "Bearer "+c.token)
	rec := httptest.NewRecorder()
	c.h.ServeHTTP(rec, req)
	return rec.Code
}

func TestCover(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	al := newSharedAlbum(t, ta)
	md := upload(t, ta, "bruno", al, 1000, nil)
	drain(t, ta)

	var got Album
	ta.as("ana").do("GET", al, nil, &got)
	if got.CoverURL != "" || got.CoverMediaID != nil {
		t.Fatalf("automatic at first: %+v", got)
	}
	// The automatic cover comes with the album (and the list), so the apps need no feed page for it.
	if !strings.Contains(got.AutoCoverURL, "display.webp") {
		t.Fatalf("auto cover: %+v", got)
	}
	var auto []Album
	ta.as("bruno").do("GET", "/api/albums", nil, &auto)
	if len(auto) != 1 || !strings.Contains(auto[0].AutoCoverURL, "display.webp") {
		t.Fatalf("auto cover in the list: %+v", auto)
	}
	// Only the owner chooses.
	if code := ta.as("bruno").do("PUT", al+"/cover", map[string]any{"media_id": md.ID}, nil); code != 403 {
		t.Fatalf("member sets cover: %d", code)
	}
	// One of the album's photos: its display version, and no automatic one beside it.
	got = Album{}
	if code := ta.as("ana").do("PUT", al+"/cover", map[string]any{"media_id": md.ID}, &got); code != 200 ||
		got.CoverMediaID == nil || *got.CoverMediaID != md.ID || !strings.Contains(got.CoverURL, "display.webp") || got.AutoCoverURL != "" {
		t.Fatalf("media cover: %d %+v", code, got)
	}
	var other Album
	ta.as("ana").do("POST", "/api/albums", map[string]any{"kind": "trip", "title": "Outro"}, &other)
	if code := ta.as("ana").do("PUT", "/api/albums/"+other.ID+"/cover", map[string]any{"media_id": md.ID}, nil); code != 400 {
		t.Fatalf("photo of another album: %d", code)
	}
	// An album without pictures still says so (an older server wouldn't send the field at all).
	var raw map[string]any
	ta.as("ana").do("GET", "/api/albums/"+other.ID, nil, &raw)
	if v, ok := raw["auto_cover_url"]; !ok || v != "" {
		t.Fatalf("empty album's auto cover: %v %v", v, ok)
	}
	// A photo of its own.
	if code := ta.as("ana").raw("PUT", al+"/cover", "image/jpeg", []byte("jpeg")); code != 200 {
		t.Fatalf("own cover: %d", code)
	}
	ta.as("bruno").do("GET", al, nil, &got)
	if got.CoverMediaID != nil || !strings.Contains(got.CoverURL, "covers/") {
		t.Fatalf("own cover seen by bruno: %+v", got)
	}
	var list []Album
	ta.as("bruno").do("GET", "/api/albums", nil, &list)
	if list[0].CoverURL == "" {
		t.Fatalf("list without cover: %+v", list[0])
	}
	if code := ta.as("ana").raw("PUT", al+"/cover", "image/gif", []byte("gif")); code != 400 {
		t.Fatalf("gif cover: %d", code)
	}
	// Back to automatic; the own photo leaves the bucket.
	var cleared Album
	if code := ta.as("ana").do("DELETE", al+"/cover", nil, &cleared); code != 200 || cleared.CoverURL != "" {
		t.Fatalf("clear: %d %+v", code, cleared)
	}
	for k := range ta.store.objects {
		if strings.HasPrefix(k, "covers/") {
			t.Fatalf("old cover left: %s", k)
		}
	}
	// A chosen photo that's deleted: automatic again.
	ta.as("ana").do("PUT", al+"/cover", map[string]any{"media_id": md.ID}, nil)
	ta.as("bruno").do("DELETE", "/api/media/"+md.ID, nil, nil)
	var after Album
	ta.as("ana").do("GET", al, nil, &after)
	if after.CoverMediaID != nil || after.CoverURL != "" {
		t.Fatalf("after deleting the cover photo: %+v", after)
	}
}

type notifList struct {
	Items  []Notification `json:"items"`
	Unread int            `json:"unread"`
}

func TestNotifications(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla")
	al := newSharedAlbum(t, ta) // ana owns, bruno is in
	list := func(who string) notifList {
		var l notifList
		if code := ta.as(who).do("GET", "/api/notifications", nil, &l); code != 200 {
			t.Fatalf("list %s: %d", who, code)
		}
		return l
	}

	// Carla asks to join (twice): the owner is told once. Bruno's request (newSharedAlbum) went away
	// when it was approved.
	var a Album
	ta.as("ana").do("GET", al, nil, &a)
	ta.as("carla").do("POST", "/api/invites/"+a.InviteCode+"/join", nil, nil)
	ta.as("carla").do("POST", "/api/invites/"+a.InviteCode+"/join", nil, nil)
	if l := list("ana"); l.Unread != 1 || l.Items[0].Kind != "request" || l.Items[0].Text != "Carla pediu para entrar no álbum Praia." {
		t.Fatalf("request: %+v", l)
	}
	// Approved: carla is told, and ana's request notification goes.
	ta.as("ana").do("POST", al+"/requests/"+userID(t, ta, "carla")+"/approve", nil, nil)
	if l := list("ana"); l.Unread != 0 {
		t.Fatalf("request after approval: %+v", l)
	}
	if l := list("carla"); l.Unread != 1 || l.Items[0].Kind != "approved" || l.Items[0].Text != "Ana aprovou sua entrada no álbum Praia." {
		t.Fatalf("approved: %+v", l)
	}
	ta.as("carla").do("POST", "/api/notifications/read", nil, nil)
	ta.as("bruno").do("POST", "/api/notifications/read", nil, nil) // his own "approved"

	// Bruno sends 3 photos: one notification each for ana and carla, counting 3; none for bruno.
	var ids []string
	for range 3 {
		ids = append(ids, upload(t, ta, "bruno", al, 1000, nil).ID)
	}
	l := list("carla")
	if l.Unread != 1 || l.Items[0].Kind != "media" || l.Items[0].Count != 3 || l.Items[0].Text != "Bruno enviou 3 fotos e vídeos em Praia." {
		t.Fatalf("media for carla: %+v", l)
	}
	if l := list("bruno"); l.Unread != 0 {
		t.Fatalf("bruno told about himself: %+v", l)
	}

	drain(t, ta) // thumbnails, for the notifications' pictures

	// Ana likes and comments on bruno's photo.
	ta.as("ana").do("PUT", "/api/media/"+ids[0]+"/like", nil, nil)
	ta.as("ana").do("PUT", "/api/media/"+ids[0]+"/like", nil, nil) // twice: one
	ta.as("ana").do("POST", "/api/media/"+ids[0]+"/comments", map[string]any{"body": "Que vista linda!"}, nil)
	l = list("bruno")
	if l.Unread != 2 || l.Items[0].Kind != "comment" || l.Items[0].Text != "Ana comentou na sua foto: “Que vista linda!”" ||
		l.Items[1].Kind != "like" || l.Items[1].MediaID == nil || *l.Items[1].MediaID != ids[0] || l.Items[1].ThumbURL == "" {
		t.Fatalf("bruno: %+v", l)
	}
	// Unliking takes the unread like back.
	ta.as("ana").do("DELETE", "/api/media/"+ids[0]+"/like", nil, nil)
	if l := list("bruno"); l.Unread != 1 {
		t.Fatalf("after unlike: %+v", l)
	}

	// Reading everything.
	if code := ta.as("bruno").do("POST", "/api/notifications/read", nil, nil); code != 204 {
		t.Fatalf("read: %d", code)
	}
	var u map[string]int
	ta.as("bruno").do("GET", "/api/notifications/unread", nil, &u)
	if u["unread"] != 0 || list("bruno").Items[0].Read != true {
		t.Fatalf("after read: %+v", u)
	}

	// A read media notification isn't added to: a new photo starts a new one.
	ta.as("carla").do("POST", "/api/notifications/read", nil, nil)
	upload(t, ta, "bruno", al, 1000, nil)
	if l := list("carla"); l.Unread != 1 || l.Items[0].Count != 1 || l.Items[0].Text != "Bruno enviou uma foto em Praia." {
		t.Fatalf("new batch: %+v", l)
	}

	// Leaving the album takes its notifications away.
	var me Person
	ta.as("carla").do("GET", "/api/me", nil, &me)
	ta.as("carla").do("DELETE", al+"/members/"+me.ID, nil, nil)
	if l := list("carla"); len(l.Items) != 0 || l.Unread != 0 {
		t.Fatalf("after leaving: %+v", l)
	}
	var n int
	ta.db.QueryRow(context.Background(), `SELECT count(*) FROM notifications`).Scan(&n)
	_ = http.StatusOK
	if n == 0 {
		t.Fatal("everyone's notifications gone")
	}
}
