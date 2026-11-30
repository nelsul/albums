package main

import (
	"strings"
	"testing"
)

func TestLikes(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla")
	al := newSharedAlbum(t, ta)
	md := upload(t, ta, "ana", al, 1000, nil)
	path := "/api/media/" + md.ID

	var st likeState
	for range 2 { // liking twice is fine
		if code := ta.as("bruno").do("PUT", path+"/like", nil, &st); code != 200 || st.LikeCount != 1 || !st.Liked {
			t.Fatalf("bruno likes: %d %+v", code, st)
		}
	}
	if code := ta.as("ana").do("PUT", path+"/like", nil, &st); code != 200 || st.LikeCount != 2 || !st.Liked {
		t.Fatalf("ana likes: %d %+v", code, st)
	}

	// The feed and the photo say how many liked it, and whether I did.
	var f feed
	ta.as("bruno").do("GET", al+"/media", nil, &f)
	if len(f.Items) != 1 || f.Items[0].LikeCount != 2 || !f.Items[0].Liked || f.Items[0].CommentCount != 0 {
		t.Fatalf("feed: %+v", f.Items)
	}
	if code := ta.as("bruno").do("DELETE", path+"/like", nil, &st); code != 200 || st.LikeCount != 1 || st.Liked {
		t.Fatalf("bruno unlikes: %d %+v", code, st)
	}
	var got Media
	ta.as("bruno").do("GET", path, nil, &got)
	if got.LikeCount != 1 || got.Liked {
		t.Fatalf("media after unlike: %+v", got)
	}
	var who []Person
	if code := ta.as("bruno").do("GET", path+"/likes", nil, &who); code != 200 || len(who) != 1 || who[0].Handle != "ana" {
		t.Fatalf("likes: %d %+v", code, who)
	}

	// Outside the album: as if it didn't exist.
	if code := ta.as("carla").do("PUT", path+"/like", nil, nil); code != 404 {
		t.Fatalf("outsider likes: %d", code)
	}
	if code := ta.as("carla").do("GET", path+"/likes", nil, nil); code != 404 {
		t.Fatalf("outsider lists likes: %d", code)
	}
}

func TestComments(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla", "davi")
	al := newSharedAlbum(t, ta)
	// carla joins too; bruno sends the photo.
	var a Album
	ta.as("ana").do("GET", al, nil, &a)
	ta.as("carla").do("POST", "/api/invites/"+a.InviteCode+"/join", nil, nil)
	md := upload(t, ta, "bruno", al, 1000, nil)
	path := "/api/media/" + md.ID + "/comments"

	var c1, c2, c3 Comment
	if code := ta.as("carla").do("POST", path, map[string]any{"body": "  Que vista!  "}, &c1); code != 201 || c1.Body != "Que vista!" || c1.Author.Handle != "carla" {
		t.Fatalf("carla comments: %d %+v", code, c1)
	}
	ta.as("ana").do("POST", path, map[string]any{"body": "Linda"}, &c2)
	ta.as("carla").do("POST", path, map[string]any{"body": "De novo"}, &c3)
	if code := ta.as("ana").do("POST", path, map[string]any{"body": "   "}, nil); code != 400 {
		t.Fatalf("empty comment: %d", code)
	}
	if code := ta.as("ana").do("POST", path, map[string]any{"body": strings.Repeat("é", 1001)}, nil); code != 400 {
		t.Fatalf("long comment: %d", code)
	}

	var list []Comment
	if code := ta.as("bruno").do("GET", path, nil, &list); code != 200 || len(list) != 3 || list[0].ID != c1.ID || list[2].ID != c3.ID {
		t.Fatalf("list: %d %+v", code, list)
	}
	var f feed
	ta.as("ana").do("GET", al+"/media", nil, &f)
	if f.Items[0].CommentCount != 3 {
		t.Fatalf("comment_count: %+v", f.Items[0])
	}

	// Deleting: not someone else's comment on someone else's photo in someone else's album...
	if code := ta.as("carla").do("DELETE", "/api/comments/"+c2.ID, nil, nil); code != 403 {
		t.Fatalf("carla deletes ana's: %d", code)
	}
	// ...but my own, any on the photo I sent, and any in the album I own.
	if code := ta.as("carla").do("DELETE", "/api/comments/"+c1.ID, nil, nil); code != 204 {
		t.Fatalf("carla deletes hers: %d", code)
	}
	if code := ta.as("bruno").do("DELETE", "/api/comments/"+c2.ID, nil, nil); code != 204 {
		t.Fatalf("uploader deletes: %d", code)
	}
	if code := ta.as("ana").do("DELETE", "/api/comments/"+c3.ID, nil, nil); code != 204 {
		t.Fatalf("owner deletes: %d", code)
	}
	if code := ta.as("ana").do("DELETE", "/api/comments/"+c3.ID, nil, nil); code != 404 {
		t.Fatalf("deleted twice: %d", code)
	}

	// Outside the album: 404 for the list, adding and deleting.
	var c4 Comment
	ta.as("ana").do("POST", path, map[string]any{"body": "Oi"}, &c4)
	for _, tc := range []struct{ method, path string }{{"GET", path}, {"POST", path}, {"DELETE", "/api/comments/" + c4.ID}} {
		if code := ta.as("davi").do(tc.method, tc.path, map[string]any{"body": "x"}, nil); code != 404 {
			t.Fatalf("outsider %s %s: %d", tc.method, tc.path, code)
		}
	}

	// Comments and likes go with the photo.
	ta.as("ana").do("PUT", "/api/media/"+md.ID+"/like", nil, nil)
	if code := ta.as("bruno").do("DELETE", "/api/media/"+md.ID, nil, nil); code != 204 {
		t.Fatalf("delete media: %d", code)
	}
	var n int
	ta.db.QueryRow(t.Context(), `SELECT (SELECT count(*) FROM media_comments) + (SELECT count(*) FROM media_likes)`).Scan(&n)
	if n != 0 {
		t.Fatalf("%d reactions left after deleting the photo", n)
	}
}
