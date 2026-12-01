package main

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"sync"
	"testing"
)

// fakeCopier is Viagem's bucket: files by key and size; copies land in the Albums fake bucket.
type fakeCopier struct {
	mu     sync.Mutex
	src    map[string]int64
	dst    *fakeStore
	copies int
}

func (c *fakeCopier) SourceSize(_ context.Context, key string) (int64, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if n, ok := c.src[key]; ok {
		return n, nil
	}
	return 0, errors.New("not found")
}

func (c *fakeCopier) Copy(ctx context.Context, srcKey, dstKey, _ string) error {
	n, err := c.SourceSize(ctx, srcKey)
	if err != nil {
		return err
	}
	c.mu.Lock()
	c.copies++
	c.mu.Unlock()
	c.dst.object(dstKey, n)
	return nil
}

// A small Viagem: Ana and Bruno, a photo with a caption and a place, a video, and a GIF Albums
// doesn't take. Times are in the export's format (Postgres json).
const viagemSample = `{
  "users": [{"id": "11111111-1111-4111-8111-111111111111", "email": "ana@example.test"},
            {"id": "22222222-2222-4222-8222-222222222222", "email": "BRUNO@example.test"}],
  "media": [
    {"id": "aaaaaaaa-0000-4000-8000-000000000001", "user_id": "22222222-2222-4222-8222-222222222222", "kind": "photo",
     "mime_type": "image/heic", "size_bytes": 3000, "original_name": "IMG_1.HEIC", "original_key": "originals/u2/a1/IMG_1.HEIC",
     "thumb_key": "thumbs/a1.webp", "taken_at": "2026-11-14T15:43:51-03:00", "created_at": "2026-11-14T19:00:00.123456+00:00",
     "caption": "Jardim Botânico", "lat": -25.4419, "lng": -49.2399},
    {"id": "aaaaaaaa-0000-4000-8000-000000000002", "user_id": "11111111-1111-4111-8111-111111111111", "kind": "video",
     "mime_type": "video/quicktime", "size_bytes": 90000, "original_name": "IMG_2.MOV", "original_key": "originals/u1/a2/IMG_2.MOV",
     "thumb_key": null, "taken_at": null, "created_at": "2026-11-15T12:00:00+00:00", "caption": "", "lat": null, "lng": null},
    {"id": "aaaaaaaa-0000-4000-8000-000000000003", "user_id": "11111111-1111-4111-8111-111111111111", "kind": "photo",
     "mime_type": "image/gif", "size_bytes": 10, "original_name": "x.gif", "original_key": "originals/u1/a3/x.gif",
     "thumb_key": null, "taken_at": null, "created_at": "2026-11-15T12:00:00+00:00", "caption": "", "lat": null, "lng": null}
  ],
  "likes": [{"user_id": "11111111-1111-4111-8111-111111111111", "media_id": "aaaaaaaa-0000-4000-8000-000000000001", "created_at": "2026-11-14T20:00:00+00:00"},
            {"user_id": "22222222-2222-4222-8222-222222222222", "media_id": "aaaaaaaa-0000-4000-8000-000000000001", "created_at": "2026-11-14T20:01:00+00:00"},
            {"user_id": "22222222-2222-4222-8222-222222222222", "media_id": "aaaaaaaa-0000-4000-8000-000000000003", "created_at": "2026-11-15T20:00:00+00:00"}],
  "comments": [{"id": "cccccccc-0000-4000-8000-000000000001", "user_id": "11111111-1111-4111-8111-111111111111",
                "media_id": "aaaaaaaa-0000-4000-8000-000000000001", "body": "LONG", "created_at": "2026-11-14T21:00:00+00:00"}],
  "roteiro": {
    "places": [{"id": "jardim-botanico", "name": "Jardim Botânico", "category": "passeio", "lat": -25.4419, "lng": -49.2399,
                "address": "R. Eng. Ostoja Roguski", "hours": "6h–20h", "price": "grátis", "description": "A estufa", "link": "https://maps.app.goo.gl/x"},
               {"id": "madalosso", "name": "Madalosso", "category": "comer", "lat": -25.38, "lng": -49.29,
                "address": "", "hours": "", "price": "", "description": "", "link": "http://insecure"}],
    "days": [{"date": "2026-11-14", "title": "Parques", "lead": "Dia dos parques"}, {"date": "2026-11-15", "title": "", "lead": ""}],
    "stops": [{"id": "dddddddd-0000-4000-8000-000000000001", "day": "2026-11-14", "position": 0, "time": "9h", "place_id": "jardim-botanico",
               "label": "", "transport": "turismo", "note": "", "visited_at": "2026-11-14T12:00:00+00:00", "visited_by": "22222222-2222-4222-8222-222222222222"},
              {"id": "dddddddd-0000-4000-8000-000000000002", "day": "2026-11-14", "position": 1, "time": "20h", "place_id": null,
               "label": "Jantar em casa", "transport": "pe", "note": "", "visited_at": null, "visited_by": null}],
    "stays": [{"id": "eeeeeeee-0000-4000-8000-000000000001", "name": "Airbnb do Batel", "kind": "airbnb", "lat": -25.44, "lng": -49.29,
               "address": "Batel", "link": "", "check_in": "2026-11-11", "check_out": "2026-11-18"}],
    "stay_guests": [{"stay_id": "eeeeeeee-0000-4000-8000-000000000001", "user_id": "11111111-1111-4111-8111-111111111111"},
                    {"stay_id": "eeeeeeee-0000-4000-8000-000000000001", "user_id": "22222222-2222-4222-8222-222222222222"}]
  }
}`

func sampleExport(t *testing.T) viagemExport {
	t.Helper()
	var exp viagemExport
	if err := json.Unmarshal([]byte(strings.Replace(viagemSample, "LONG", strings.Repeat("ó", 1200), 1)), &exp); err != nil {
		t.Fatal(err)
	}
	return exp
}

// accountsOf is what accounts.sql exports: the test people's ids and emails.
func accountsOf(ta *testApp) []knownAccount {
	var out []knownAccount
	for _, p := range ta.fake.people {
		out = append(out, knownAccount{ID: p.ID, Email: strings.ToUpper(p.Email[:1]) + p.Email[1:]})
	}
	return out
}

func viagemBucket(ta *testApp) *fakeCopier {
	return &fakeCopier{dst: ta.store, src: map[string]int64{
		"originals/u2/a1/IMG_1.HEIC": 3000, "thumbs/a1.webp": 40, "originals/u1/a2/IMG_2.MOV": 90000, "originals/u1/a3/x.gif": 10,
	}}
}

func TestImportViagemDryRunChangesNothing(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	cp := viagemBucket(ta)
	delete(cp.src, "originals/u1/a2/IMG_2.MOV")
	rep, err := ta.importViagem(context.Background(), sampleExport(t), accountsOf(ta), cp, "ana@example.test", false)
	if err != nil {
		t.Fatal(err)
	}
	if rep.People != 2 || rep.Matched != 2 || rep.Photos != 1 || rep.Videos != 1 || rep.Skipped != 1 || rep.Missing != 1 ||
		rep.Captions != 1 || rep.Located != 1 || rep.Likes != 2 || rep.Comments != 1 || rep.CommentsCut != 1 || rep.Bytes != 93000 ||
		rep.Places != 2 || rep.Days != 1 || rep.Stops != 2 || rep.Stays != 1 || rep.Guests != 2 {
		t.Fatalf("report: %+v", rep)
	}
	var n int
	ta.db.QueryRow(context.Background(), `SELECT (SELECT count(*) FROM albums) + (SELECT count(*) FROM media) + (SELECT count(*) FROM trip_places) + (SELECT count(*) FROM trip_stops)`).Scan(&n)
	if n != 0 || cp.copies != 0 {
		t.Fatalf("dry run wrote: %d rows, %d copies", n, cp.copies)
	}
}

func TestImportViagem(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	cp := viagemBucket(ta)
	ctx := context.Background()
	if _, err := ta.importViagem(ctx, sampleExport(t), accountsOf(ta), cp, "ana@example.test", true); err != nil {
		t.Fatal(err)
	}

	// The album, with Ana as owner and Bruno in it.
	var al Album
	if code := ta.as("bruno").do("GET", "/api/albums/"+viagemAlbumID, nil, &al); code != 200 || al.Title != "Curitiba" || al.Kind != "trip" || al.MemberCount != 2 || al.Role != "member" {
		t.Fatalf("album: %d %+v", code, al)
	}
	var f feed
	ta.as("ana").do("GET", "/api/albums/"+viagemAlbumID+"/media", nil, &f)
	if len(f.Items) != 2 {
		t.Fatalf("feed: %d items", len(f.Items))
	}
	photo, video := f.Items[0], f.Items[1] // newest moment first: the video was sent after the photo was taken
	if photo.ID != "aaaaaaaa-0000-4000-8000-000000000001" {
		photo, video = video, photo
	}
	if photo.Uploader.Handle != "bruno" || photo.Caption != "Jardim Botânico" || photo.Lat == nil || *photo.Lat != -25.4419 ||
		photo.TakenAt == nil || photo.Processing != "pending" || photo.PreviewURL == "" || photo.LikeCount != 2 || photo.CommentCount != 1 || photo.URL == "" {
		t.Fatalf("photo: %+v", photo)
	}
	if video.Kind != "video" || video.Uploader.Handle != "ana" || video.PreviewURL != "" || video.Lat != nil {
		t.Fatalf("video: %+v", video)
	}
	if !ta.store.has("originals/"+viagemAlbumID+"/aaaaaaaa-0000-4000-8000-000000000001.heic") ||
		!ta.store.has(derivedBase(viagemAlbumID, photo.ID)+"preview.webp") {
		t.Fatalf("files: %v", ta.store.objects)
	}
	var comments []Comment
	ta.as("ana").do("GET", "/api/media/"+photo.ID+"/comments", nil, &comments)
	if len(comments) != 1 || len([]rune(comments[0].Body)) != 1000 || !strings.HasSuffix(comments[0].Body, "…") {
		t.Fatalf("comments: %d", len(comments))
	}

	// The roteiro: places (the photo taken there shows up), the day's title, the stops with "Fomos!"
	// by Bruno, and the stay with both of them.
	var rt Roteiro
	if code := ta.as("bruno").do("GET", "/api/albums/"+viagemAlbumID+"/roteiro", nil, &rt); code != 200 {
		t.Fatalf("roteiro: %d", code)
	}
	if len(rt.Places) != 2 || len(rt.Stops) != 2 || len(rt.Stays) != 1 || len(rt.Days) != 1 || rt.Days[0].Title != "Parques" {
		t.Fatalf("roteiro: %+v", rt)
	}
	var jb TripPlace
	for _, p := range rt.Places {
		if p.Name == "Jardim Botânico" {
			jb = p
		} else if p.Link != "" || p.Category != "comer" {
			t.Fatalf("madalosso: %+v", p)
		}
	}
	if jb.Note != "A estufa\ngrátis" || jb.Link == "" || len(jb.Photos) != 1 {
		t.Fatalf("place: %+v", jb)
	}
	if s0 := rt.Stops[0]; s0.PlaceID == nil || *s0.PlaceID != jb.ID || s0.VisitedAt == nil || s0.Transport != "Linha Turismo" || rt.Stops[1].Label != "Jantar em casa" {
		t.Fatalf("stops: %+v", rt.Stops)
	}
	if st := rt.Stays[0]; len(st.Guests) != 2 || *st.CheckIn != "2026-11-11" {
		t.Fatalf("stay: %+v", st)
	}

	// The worker makes the Albums versions, keeping the location from Viagem.
	ta.App.proc.(*fakeProcessor).gps = &[2]float64{1, 2}
	drain(t, ta)
	var done Media
	ta.as("ana").do("GET", "/api/media/"+photo.ID, nil, &done)
	if done.Processing != "done" || done.ThumbURL == "" || *done.Lat != -25.4419 {
		t.Fatalf("processed: %+v", done)
	}

	// Again: nothing new.
	copies := cp.copies
	rep, err := ta.importViagem(ctx, sampleExport(t), accountsOf(ta), cp, "ana@example.test", true)
	if err != nil || rep.Already != 2 || cp.copies != copies {
		t.Fatalf("second run: %v %+v (%d copies)", err, rep, cp.copies-copies)
	}
	var n int
	ta.db.QueryRow(ctx, `SELECT (SELECT count(*) FROM media) * 100 + (SELECT count(*) FROM media_likes) * 10 + (SELECT count(*) FROM media_comments)`).Scan(&n)
	if n != 221 {
		t.Fatalf("rows after the second run: %d", n)
	}
	ta.db.QueryRow(ctx, `SELECT (SELECT count(*) FROM trip_places) * 1000 + (SELECT count(*) FROM trip_stops) * 100 + (SELECT count(*) FROM trip_stays) * 10 + (SELECT count(*) FROM trip_stay_guests)`).Scan(&n)
	if n != 2212 {
		t.Fatalf("roteiro rows after the second run: %d", n)
	}
}

func TestImportViagemNeedsAnAccountForEveryoneWithContent(t *testing.T) {
	ta := newTestApp(t, "ana") // Bruno has no account, and sent a photo
	rep, err := ta.importViagem(context.Background(), sampleExport(t), accountsOf(ta), viagemBucket(ta), "ana@example.test", true)
	if err == nil || len(rep.Blocking) != 1 || rep.Blocking[0] != "22222222-2222-4222-8222-222222222222" {
		t.Fatalf("got %v %+v", err, rep)
	}
	var n int
	ta.db.QueryRow(context.Background(), `SELECT count(*) FROM albums`).Scan(&n)
	if n != 0 {
		t.Fatal("imported anyway")
	}
}

func TestImportViagemLeavesOutPeopleWithoutAccountOrContent(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno")
	exp := sampleExport(t)
	// Carlos was in Viagem but never posted, liked or commented, and has no account.
	exp.Users = append(exp.Users, struct {
		ID    string `json:"id"`
		Email string `json:"email"`
	}{ID: "33333333-3333-4333-8333-333333333333", Email: "carlos@example.test"})
	// A ProRAW photo comes too.
	exp.Media = append(exp.Media, viagemMedia{ID: "aaaaaaaa-0000-4000-8000-000000000004", UserID: "11111111-1111-4111-8111-111111111111", Kind: "photo",
		MimeType: "image/x-adobe-dng", SizeBytes: 500, OriginalName: "IMG_4.DNG", OriginalKey: "originals/u1/a4/IMG_4.DNG"})
	cp := viagemBucket(ta)
	cp.src["originals/u1/a4/IMG_4.DNG"] = 500
	rep, err := ta.importViagem(context.Background(), exp, accountsOf(ta), cp, "ana@example.test", true)
	if err != nil || len(rep.Unmatched) != 1 || len(rep.Blocking) != 0 || rep.Photos != 2 {
		t.Fatalf("got %v %+v", err, rep)
	}
	var al Album
	ta.as("ana").do("GET", "/api/albums/"+viagemAlbumID, nil, &al)
	if al.MemberCount != 2 {
		t.Fatalf("members: %d", al.MemberCount)
	}
	if !ta.store.has("originals/" + viagemAlbumID + "/aaaaaaaa-0000-4000-8000-000000000004.dng") {
		t.Fatal("the DNG wasn't copied")
	}
}
