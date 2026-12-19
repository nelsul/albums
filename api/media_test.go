package main

import (
	"context"
	"net/http/httptest"
	"slices"
	"testing"
	"time"
)

type startAnswer struct {
	Media     Media `json:"media"`
	PartSize  int64 `json:"part_size"`
	PartCount int   `json:"part_count"`
}

type partsAnswer struct {
	Parts []struct {
		Number int    `json:"number"`
		URL    string `json:"url"`
	} `json:"parts"`
}

type feed struct {
	Items []Media `json:"items"`
	Next  *string `json:"next"`
}

// newSharedAlbum makes an album owned by ana with bruno in it, and returns its path.
func newSharedAlbum(t *testing.T, ta *testApp) string {
	t.Helper()
	var al Album
	if code := ta.as("ana").do("POST", "/api/albums", map[string]any{"kind": "trip", "title": "Praia"}, &al); code != 201 {
		t.Fatalf("create album: %d", code)
	}
	joinApproved(t, ta, "ana", "bruno", al.ID, al.InviteCode)
	return "/api/albums/" + al.ID
}

// upload sends a whole file through the fake bucket and returns the ready media.
func upload(t *testing.T, ta *testApp, who, albumPath string, size int64, takenAt *time.Time) Media {
	t.Helper()
	c := ta.as(who)
	body := map[string]any{"filename": "IMG_0001.HEIC", "content_type": "image/heic", "size": size}
	if takenAt != nil {
		body["taken_at"] = takenAt.Format(time.RFC3339)
	}
	var st startAnswer
	if code := c.do("POST", albumPath+"/media", body, &st); code != 201 {
		t.Fatalf("start: %d", code)
	}
	ta.store.put(st.Media.objectKeyFromStore(ta), size)
	etags := make([]string, st.PartCount)
	for i := range etags {
		etags[i] = "etag"
	}
	var md Media
	if code := c.do("POST", "/api/media/"+st.Media.ID+"/complete", map[string]any{"etags": etags}, &md); code != 200 {
		t.Fatalf("complete: %d", code)
	}
	return md
}

// objectKeyFromStore finds the bucket key of a media row (it isn't in the JSON).
func (md Media) objectKeyFromStore(ta *testApp) string {
	var key string
	if err := ta.db.QueryRow(context.Background(), `SELECT object_key FROM media WHERE id = $1`, md.ID).Scan(&key); err != nil {
		ta.t.Fatal(err)
	}
	return key
}

func TestUpload(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla")
	album := newSharedAlbum(t, ta)
	bruno, carla := ta.as("bruno"), ta.as("carla")

	var e apiError
	for _, c := range []struct {
		body map[string]any
		want string
	}{
		{map[string]any{"filename": "a.gif", "content_type": "image/gif", "size": 10}, "Formato não suportado. Envie fotos (JPG, HEIC, PNG, WEBP, DNG) ou vídeos (MP4, MOV)."},
		{map[string]any{"filename": "a.jpg", "content_type": "image/jpeg", "size": 201 << 20}, "Fotos podem ter até 200 MB."},
		{map[string]any{"filename": "a.mp4", "content_type": "video/mp4", "size": 5 << 30}, "Vídeos podem ter até 4 GB."},
		{map[string]any{"filename": "a.jpg", "content_type": "image/jpeg", "size": 0}, "Fotos podem ter até 200 MB."},
	} {
		if code := bruno.do("POST", album+"/media", c.body, &e); code != 400 || e.Error != c.want {
			t.Errorf("start %v: %d %q", c.body, code, e.Error)
		}
	}
	if code := carla.do("POST", album+"/media", map[string]any{"filename": "a.jpg", "content_type": "image/jpeg", "size": 10}, nil); code != 404 {
		t.Fatalf("outsider start: %d", code)
	}

	// A 40 MiB video: three parts of 16 MiB at most.
	size := int64(40 << 20)
	var st startAnswer
	if code := bruno.do("POST", album+"/media", map[string]any{"filename": `C:\fotos\VID_1.MOV`, "content_type": "video/quicktime", "size": size}, &st); code != 201 ||
		st.PartCount != 3 || st.PartSize != partSize || st.Media.Status != "uploading" || st.Media.Kind != "video" ||
		st.Media.OriginalName != "VID_1.MOV" || st.Media.URL != "" || st.Media.Uploader.Handle != "bruno" {
		t.Fatalf("start: %d %+v", code, st)
	}
	mediaPath := "/api/media/" + st.Media.ID
	key := st.Media.objectKeyFromStore(ta)

	// Only the uploader asks for part URLs, for parts that exist.
	if code := ta.as("ana").do("POST", mediaPath+"/parts", map[string]any{"parts": []int{1}}, nil); code != 403 {
		t.Fatalf("owner asks parts: %d", code)
	}
	if code := bruno.do("POST", mediaPath+"/parts", map[string]any{"parts": []int{4}}, nil); code != 400 {
		t.Fatalf("part out of range: %d", code)
	}
	var parts partsAnswer
	if code := bruno.do("POST", mediaPath+"/parts", map[string]any{"parts": []int{1, 2, 3}}, &parts); code != 200 || len(parts.Parts) != 3 || parts.Parts[2].Number != 3 {
		t.Fatalf("parts: %d %+v", code, parts)
	}

	// Not in the feed until it's complete, and others can't see it yet.
	var f feed
	if code := ta.as("ana").do("GET", album+"/media", nil, &f); code != 200 || len(f.Items) != 0 {
		t.Fatalf("feed while uploading: %d %+v", code, f)
	}
	if code := ta.as("ana").do("GET", mediaPath, nil, nil); code != 404 {
		t.Fatalf("other sees upload: %d", code)
	}

	// Missing parts, then a file of the wrong size: refused, and the wrong one is dropped.
	if code := bruno.do("POST", mediaPath+"/complete", map[string]any{"etags": []string{"a", "b"}}, &e); code != 400 || e.Error != "Faltam partes do arquivo." {
		t.Fatalf("complete missing: %d %q", code, e.Error)
	}
	ta.store.put(key, size-1)
	if code := bruno.do("POST", mediaPath+"/complete", map[string]any{"etags": []string{"a", "b", "c"}}, &e); code != 400 {
		t.Fatalf("complete wrong size: %d %q", code, e.Error)
	}
	if code := bruno.do("GET", mediaPath, nil, nil); code != 404 {
		t.Fatalf("wrong size kept: %d", code)
	}

	// The right way.
	md := upload(t, ta, "bruno", album, size, nil)
	if md.Status != "ready" || md.URL == "" || md.SizeBytes != size {
		t.Fatalf("ready: %+v", md)
	}
	if code := bruno.do("POST", "/api/media/"+md.ID+"/complete", map[string]any{"etags": []string{"a", "b", "c"}}, nil); code != 409 {
		t.Fatalf("complete twice: %d", code)
	}
	var got Media
	if code := ta.as("ana").do("GET", "/api/media/"+md.ID, nil, &got); code != 200 || got.URL == "" {
		t.Fatalf("get ready: %d %+v", code, got)
	}
	if code := carla.do("GET", "/api/media/"+md.ID, nil, nil); code != 404 {
		t.Fatalf("outsider get: %d", code)
	}
}

// A "complete" cut off after the file was joined in the bucket (the phone lost its connection)
// left it "uploading": asking again finishes it, instead of 400 and the file sent all over again.
func TestCompleteAfterOneThatWasCutOff(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	album := newSharedAlbum(t, ta)
	bruno := ta.as("bruno")
	size := int64(5000)
	var st startAnswer
	if code := bruno.do("POST", album+"/media", map[string]any{"filename": "a.jpg", "content_type": "image/jpeg", "size": size}, &st); code != 201 {
		t.Fatalf("start: %d", code)
	}
	key := st.Media.objectKeyFromStore(ta)
	ta.store.put(key, size)
	// What the first request got done before it was cut off: the parts joined, nothing marked.
	var uploadID string
	if err := ta.db.QueryRow(context.Background(), `SELECT upload_id FROM media WHERE id = $1`, st.Media.ID).Scan(&uploadID); err != nil {
		t.Fatal(err)
	}
	if err := ta.store.Complete(context.Background(), key, uploadID, []string{"etag"}); err != nil {
		t.Fatal(err)
	}
	var md Media
	if code := bruno.do("POST", "/api/media/"+st.Media.ID+"/complete", map[string]any{"etags": []string{"etag"}}, &md); code != 200 || md.Status != "ready" || md.URL == "" {
		t.Fatalf("complete again: %d %+v", code, md)
	}
	var f feed
	if code := ta.as("ana").do("GET", album+"/media", nil, &f); code != 200 || len(f.Items) != 1 || f.Items[0].ID != md.ID {
		t.Fatalf("feed: %d %+v", code, f)
	}

	// Parts that were never sent are still refused, and the upload stays to be finished.
	if code := bruno.do("POST", album+"/media", map[string]any{"filename": "b.jpg", "content_type": "image/jpeg", "size": size}, &st); code != 201 {
		t.Fatalf("start: %d", code)
	}
	if code := bruno.do("POST", "/api/media/"+st.Media.ID+"/complete", map[string]any{"etags": []string{"etag"}}, nil); code != 400 {
		t.Fatalf("complete with nothing sent: %d", code)
	}
	if code := bruno.do("GET", "/api/media/"+st.Media.ID, nil, nil); code != 200 {
		t.Fatalf("upload gone after a refused complete: %d", code)
	}
}

// The home feed: every album the person is in, in one list, newest moment first.
func TestHomeFeed(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla")
	shared := newSharedAlbum(t, ta) // ana's, with bruno
	var own, hers Album
	if code := ta.as("bruno").do("POST", "/api/albums", map[string]any{"kind": "birthday", "title": "Festa"}, &own); code != 201 {
		t.Fatalf("create: %d", code)
	}
	if code := ta.as("carla").do("POST", "/api/albums", map[string]any{"kind": "wedding", "title": "Casamento"}, &hers); code != 201 {
		t.Fatalf("create: %d", code)
	}
	day := time.Date(2027, 1, 12, 18, 0, 0, 0, time.UTC)
	a1 := upload(t, ta, "ana", shared, 1000, ptr(day))
	b1 := upload(t, ta, "bruno", "/api/albums/"+own.ID, 1000, ptr(day.Add(time.Hour)))
	a2 := upload(t, ta, "bruno", shared, 1000, ptr(day.Add(2*time.Hour)))
	upload(t, ta, "carla", "/api/albums/"+hers.ID, 1000, ptr(day.Add(3*time.Hour)))

	// Bruno is in two of the three albums: their photos together, each saying its album.
	var page feed
	if code := ta.as("bruno").do("GET", "/api/feed?limit=2", nil, &page); code != 200 || len(page.Items) != 2 ||
		page.Items[0].ID != a2.ID || page.Items[1].ID != b1.ID || page.Items[1].AlbumID != own.ID || page.Next == nil {
		t.Fatalf("page 1: %d %+v", code, page)
	}
	var page2 feed
	if code := ta.as("bruno").do("GET", "/api/feed?limit=2&before="+*page.Next, nil, &page2); code != 200 || len(page2.Items) != 1 ||
		page2.Items[0].ID != a1.ID || page2.Next != nil {
		t.Fatalf("page 2: %d %+v", code, page2)
	}
	// Ana isn't in bruno's album, Carla only in her own.
	if code := ta.as("ana").do("GET", "/api/feed", nil, &page); code != 200 || len(page.Items) != 2 || page.Items[0].ID != a2.ID || page.Items[1].ID != a1.ID {
		t.Fatalf("ana: %d %+v", code, page)
	}
	if code := ta.as("carla").do("GET", "/api/feed", nil, &page); code != 200 || len(page.Items) != 1 || page.Items[0].AlbumID != hers.ID {
		t.Fatalf("carla: %d %+v", code, page)
	}
	if code := ta.as("bruno").do("GET", "/api/feed?before=nope", nil, nil); code != 400 {
		t.Fatalf("bad cursor: %d", code)
	}
	// Leaving an album takes its photos out of the feed.
	var me Person
	ta.as("bruno").do("GET", "/api/me", nil, &me)
	if code := ta.as("bruno").do("DELETE", shared+"/members/"+me.ID, nil, nil); code != 204 {
		t.Fatalf("leave: %d", code)
	}
	if code := ta.as("bruno").do("GET", "/api/feed", nil, &page); code != 200 || len(page.Items) != 1 || page.Items[0].ID != b1.ID {
		t.Fatalf("after leaving: %d %+v", code, page)
	}
}

func TestFeedAndDelete(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	album := newSharedAlbum(t, ta)
	day := time.Date(2027, 1, 12, 18, 0, 0, 0, time.UTC)
	old := upload(t, ta, "ana", album, 1000, ptr(day))
	newer := upload(t, ta, "bruno", album, 2000, ptr(day.Add(time.Hour)))
	middle := upload(t, ta, "bruno", album, 3000, ptr(day.Add(30*time.Minute)))

	var page feed
	if code := ta.as("ana").do("GET", album+"/media?limit=2", nil, &page); code != 200 || len(page.Items) != 2 ||
		page.Items[0].ID != newer.ID || page.Items[1].ID != middle.ID || page.Next == nil {
		t.Fatalf("page 1: %d %+v", code, page)
	}
	var page2 feed
	if code := ta.as("ana").do("GET", album+"/media?limit=2&before="+*page.Next, nil, &page2); code != 200 || len(page2.Items) != 1 ||
		page2.Items[0].ID != old.ID || page2.Next != nil {
		t.Fatalf("page 2: %d %+v", code, page2)
	}
	if code := ta.as("ana").do("GET", album+"/media?before=nope", nil, nil); code != 400 {
		t.Fatalf("bad cursor: %d", code)
	}
	// Pages of up to 500 (a whole album in a few requests); more is refused.
	if code := ta.as("ana").do("GET", album+"/media?limit=500", nil, &page); code != 200 || len(page.Items) != 3 || page.Next != nil {
		t.Fatalf("limit 500: %d %+v", code, page)
	}
	if code := ta.as("ana").do("GET", album+"/media?limit=501", nil, nil); code != 400 {
		t.Fatalf("limit 501: %d", code)
	}
	// JSON goes gzipped to clients that ask for it.
	req := httptest.NewRequest("GET", album+"/media?limit=100", nil)
	req.Header.Set("Authorization", "Bearer tok-ana")
	req.Header.Set("Accept-Encoding", "gzip")
	rec := httptest.NewRecorder()
	ta.h.ServeHTTP(rec, req)
	if rec.Code != 200 || rec.Header().Get("Content-Encoding") != "gzip" {
		t.Fatalf("gzip: %d %q", rec.Code, rec.Header().Get("Content-Encoding"))
	}

	// Bruno can't delete Ana's photo; Ana (the owner) can delete Bruno's; Bruno his own.
	if code := ta.as("bruno").do("DELETE", "/api/media/"+old.ID, nil, nil); code != 403 {
		t.Fatalf("bruno deletes ana's: %d", code)
	}
	key := newer.objectKeyFromStore(ta)
	if code := ta.as("ana").do("DELETE", "/api/media/"+newer.ID, nil, nil); code != 204 || !slices.Contains(ta.store.removed, key) {
		t.Fatalf("owner deletes: %d %v", code, ta.store.removed)
	}
	if code := ta.as("bruno").do("DELETE", "/api/media/"+middle.ID, nil, nil); code != 204 {
		t.Fatalf("uploader deletes: %d", code)
	}

	// Deleting the album removes its files and cancels uploads in progress.
	var st startAnswer
	ta.as("bruno").do("POST", album+"/media", map[string]any{"filename": "x.jpg", "content_type": "image/jpeg", "size": 10}, &st)
	pending := st.Media.objectKeyFromStore(ta)
	oldKey := old.objectKeyFromStore(ta)
	if code := ta.as("ana").do("DELETE", album, nil, nil); code != 204 {
		t.Fatalf("delete album: %d", code)
	}
	if !slices.Contains(ta.store.removed, oldKey) || !slices.Contains(ta.store.removed, pending) {
		t.Fatalf("album files not removed: %v", ta.store.removed)
	}
}

func TestStaleUploadsAreCancelled(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	album := newSharedAlbum(t, ta)
	var st startAnswer
	ta.as("bruno").do("POST", album+"/media", map[string]any{"filename": "x.jpg", "content_type": "image/jpeg", "size": 10}, &st)
	fresh := upload(t, ta, "ana", album, 10, nil)
	ctx := context.Background()
	if _, err := ta.db.Exec(ctx, `UPDATE media SET created_at = now() - interval '4 days'`); err != nil {
		t.Fatal(err)
	}
	key := st.Media.objectKeyFromStore(ta)
	if err := ta.cleanStaleUploadsOnce(ctx); err != nil {
		t.Fatal(err)
	}
	var left int
	ta.db.QueryRow(ctx, `SELECT count(*) FROM media`).Scan(&left)
	if left != 1 || !slices.Contains(ta.store.removed, key) {
		t.Fatalf("stale: %d rows left, removed %v", left, ta.store.removed)
	}
	if code := ta.as("ana").do("GET", "/api/media/"+fresh.ID, nil, nil); code != 200 {
		t.Fatalf("ready media kept: %d", code)
	}
}

func ptr[T any](v T) *T { return &v }

func TestCaption(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	al := newSharedAlbum(t, ta)
	md := upload(t, ta, "bruno", al, 1000, nil)
	var got Media
	if code := ta.as("bruno").do("PATCH", "/api/media/"+md.ID, map[string]any{"caption": "  Pôr do sol  "}, &got); code != 200 || got.Caption != "Pôr do sol" {
		t.Fatalf("bruno sets caption: %d %q", code, got.Caption)
	}
	if code := ta.as("ana").do("PATCH", "/api/media/"+md.ID, map[string]any{"caption": "x"}, nil); code != 403 {
		t.Fatalf("someone else sets caption: %d", code)
	}
	var f feed
	ta.as("ana").do("GET", al+"/media", nil, &f)
	if f.Items[0].Caption != "Pôr do sol" || f.Items[0].Lat != nil {
		t.Fatalf("feed: %+v", f.Items[0])
	}
}

// A photo with no date of its own, added long after its album's day, goes with that day: not to the
// top of the feed as if taken when it was sent. A date of its own always wins, and the guess follows
// the album's day.
func TestUndatedPhotosGoWithTheirAlbumsDay(t *testing.T) {
	ta := newTestApp(t, "ana")
	var party, recent Album
	if code := ta.as("ana").do("POST", "/api/albums", map[string]any{"kind": "birthday", "title": "Festa de 2023", "starts_on": "2023-10-21"}, &party); code != 201 {
		t.Fatalf("create: %d", code)
	}
	if code := ta.as("ana").do("POST", "/api/albums", map[string]any{"kind": "other", "title": "Sem dia"}, &recent); code != 201 {
		t.Fatalf("create: %d", code)
	}
	lastMonth := time.Now().Add(-30 * 24 * time.Hour)
	old := upload(t, ta, "ana", "/api/albums/"+party.ID, 1000, nil)                                 // sent today, no date: the party's
	dated := upload(t, ta, "ana", "/api/albums/"+party.ID, 1000, ptr(lastMonth))                    // its own date stays
	loose := upload(t, ta, "ana", "/api/albums/"+recent.ID, 1000, nil)                              // the album has no day: when it was sent
	older := upload(t, ta, "ana", "/api/albums/"+recent.ID, 1000, ptr(lastMonth.AddDate(-1, 0, 0))) // a year before `dated`, same day and month
	drain(t, ta)

	var page feed
	if code := ta.as("ana").do("GET", "/api/feed", nil, &page); code != 200 || len(page.Items) != 4 {
		t.Fatalf("feed: %d %+v", code, page)
	}
	// Newest moment first, years included: sent now, last month, a year before that, the 2023 party.
	want := []string{loose.ID, dated.ID, older.ID, old.ID}
	for i, id := range want {
		if page.Items[i].ID != id {
			t.Fatalf("order: item %d is %s, want %s", i, page.Items[i].ID, id)
		}
	}
	noon := time.Date(2023, 10, 21, 15, 0, 0, 0, time.UTC) // noon in Brazil
	if g := page.Items[3]; !g.TakenGuessed || g.TakenAt == nil || !g.TakenAt.Equal(noon) {
		t.Fatalf("guessed: %+v", g)
	}
	if page.Items[0].TakenGuessed || page.Items[0].TakenAt != nil || page.Items[1].TakenGuessed {
		t.Fatalf("not guessed: %+v %+v", page.Items[0], page.Items[1])
	}

	// The party was a week later: the guess moves, the photo with its own date doesn't.
	if code := ta.as("ana").do("PATCH", "/api/albums/"+party.ID, map[string]any{"starts_on": "2023-10-28"}, nil); code != 200 {
		t.Fatalf("patch: %d", code)
	}
	ta.as("ana").do("GET", "/api/albums/"+party.ID+"/media", nil, &page)
	if len(page.Items) != 2 || page.Items[0].ID != dated.ID || !page.Items[1].TakenAt.Equal(noon.AddDate(0, 0, 7)) || !page.Items[1].TakenGuessed {
		t.Fatalf("after moving the day: %+v", page.Items)
	}
	// No day anymore: nothing to guess from, it's when it was sent again.
	if code := ta.as("ana").do("PATCH", "/api/albums/"+party.ID, map[string]any{"starts_on": nil}, nil); code != 200 {
		t.Fatalf("patch: %d", code)
	}
	ta.as("ana").do("GET", "/api/albums/"+party.ID+"/media", nil, &page)
	if len(page.Items) != 2 || page.Items[0].ID != old.ID || page.Items[0].TakenAt != nil || page.Items[0].TakenGuessed {
		t.Fatalf("after clearing the day: %+v", page.Items)
	}
}
