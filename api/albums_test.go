package main

import (
	"net/http"
	"strings"
	"testing"
)

func str(s string) *string { return &s }

func TestInviteCodes(t *testing.T) {
	seen := map[string]bool{}
	for i := 0; i < 200; i++ {
		c, err := newInviteCode()
		if err != nil {
			t.Fatal(err)
		}
		if len(c) != inviteCodeLen || strings.Trim(c, inviteAlphabet) != "" {
			t.Fatalf("bad code %q", c)
		}
		seen[c] = true
	}
	if len(seen) < 195 {
		t.Fatalf("codes repeat too much: %d distinct of 200", len(seen))
	}
	if got := normalizeInviteCode(" rosa-7k2x "); got != "ROSA7K2X" {
		t.Fatalf("normalize: %q", got)
	}
}

func TestAlbumValidation(t *testing.T) {
	cases := []struct {
		name string
		f    albumFields
		want string
	}{
		{"ok", albumFields{Kind: "trip", Title: "  Praia do Rosa  ", StartsOn: str("2027-01-12"), EndsOn: str("2027-01-18")}, ""},
		{"one day", albumFields{Kind: "night_out", Title: "Sexta", StartsOn: str("2027-01-12"), EndsOn: str("2027-01-12")}, ""},
		{"christmas", albumFields{Kind: "christmas", Title: "Amigo oculto", StartsOn: str("2026-12-24")}, ""},
		{"no kind", albumFields{Kind: "party", Title: "x"}, "Escolha o tipo do álbum."},
		{"no title", albumFields{Kind: "trip", Title: "   "}, "Dê um nome ao álbum."},
		{"long title", albumFields{Kind: "trip", Title: strings.Repeat("á", 81)}, "O nome pode ter até 80 letras."},
		{"bad date", albumFields{Kind: "trip", Title: "x", StartsOn: str("12/01/2027")}, "Data inválida."},
		{"backwards", albumFields{Kind: "trip", Title: "x", StartsOn: str("2027-01-18"), EndsOn: str("2027-01-12")}, "O fim não pode ser antes do começo."},
	}
	for _, c := range cases {
		if got := c.f.validate(); got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}

// Christmas albums are stored and read back, created as such or turned into one; the
// database accepts the kind too.
func TestChristmasAlbum(t *testing.T) {
	ta := newTestApp(t, "ana")
	ana := ta.as("ana")

	var al Album
	if code := ana.do("POST", "/api/albums", map[string]any{"kind": "christmas", "title": "Amigo oculto", "starts_on": "2026-12-24"}, &al); code != 201 || al.Kind != "christmas" {
		t.Fatalf("create: %d %+v", code, al)
	}
	var got Album
	if code := ana.do("GET", "/api/albums/"+al.ID, nil, &got); code != 200 || got.Kind != "christmas" {
		t.Fatalf("get: %d %+v", code, got)
	}

	var other Album
	if code := ana.do("POST", "/api/albums", map[string]any{"kind": "other", "title": "Ceia"}, &other); code != 201 {
		t.Fatalf("create other: %d", code)
	}
	if code := ana.do("PATCH", "/api/albums/"+other.ID, map[string]any{"kind": "christmas"}, &got); code != 200 || got.Kind != "christmas" || got.Title != "Ceia" {
		t.Fatalf("edit to christmas: %d %+v", code, got)
	}
	var e apiError
	if code := ana.do("PATCH", "/api/albums/"+other.ID, map[string]any{"kind": "natal"}, &e); code != 400 || e.Error != "Escolha o tipo do álbum." {
		t.Fatalf("unknown kind: %d %q", code, e.Error)
	}

	var list []Album
	if code := ana.do("GET", "/api/albums", nil, &list); code != 200 || len(list) != 2 || list[0].Kind != "christmas" || list[1].Kind != "christmas" {
		t.Fatalf("list: %d %+v", code, list)
	}
}

// Albums Lite 0.1.1 on Android shows a Christmas album as Other and sends that kind with every
// edit: the album stays Christmas. Apps that know the kind say so, and can make it other.
func TestOldAppsKeepAKindTheyDontKnow(t *testing.T) {
	ta := newTestApp(t, "ana")
	ana := ta.as("ana")

	var al, got Album
	if code := ana.do("POST", "/api/albums", map[string]any{"kind": "christmas", "title": "Amigo oculto"}, &al); code != 201 {
		t.Fatalf("create: %d", code)
	}
	if code := ana.do("PATCH", "/api/albums/"+al.ID, map[string]any{"kind": "other", "title": "Amigo oculto 2026"}, &got); code != 200 || got.Kind != "christmas" || got.Title != "Amigo oculto 2026" {
		t.Fatalf("old app: %d %+v", code, got)
	}
	// An old app can still pick a kind it knows.
	if code := ana.do("PATCH", "/api/albums/"+al.ID, map[string]any{"kind": "birthday"}, &got); code != 200 || got.Kind != "birthday" {
		t.Fatalf("old app picks a kind: %d %+v", code, got)
	}
	if code := ana.do("PATCH", "/api/albums/"+al.ID, map[string]any{"kind": "other"}, &got); code != 200 || got.Kind != "other" {
		t.Fatalf("old app, a kind it knows: %d %+v", code, got)
	}

	if code := ana.do("PATCH", "/api/albums/"+al.ID, map[string]any{"kind": "christmas"}, &got); code != 200 || got.Kind != "christmas" {
		t.Fatalf("back to christmas: %d %+v", code, got)
	}
	ana.header = http.Header{"X-Albums-Kinds": {"trip,wedding,birthday,day_out,night_out,christmas,other"}}
	if code := ana.do("PATCH", "/api/albums/"+al.ID, map[string]any{"kind": "other"}, &got); code != 200 || got.Kind != "other" {
		t.Fatalf("new app: %d %+v", code, got)
	}
}

func TestLoginRequired(t *testing.T) {
	ta := newTestApp(t, "ana")
	var e apiError
	if code := ta.anonymous().do("GET", "/api/albums", nil, &e); code != 401 || e.Error != "Entre para continuar." {
		t.Fatalf("anonymous: %d %q", code, e.Error)
	}
	c := ta.anonymous()
	c.token = "tok-nobody"
	if code := c.do("GET", "/api/albums", nil, nil); code != 401 {
		t.Fatalf("unknown session: %d", code)
	}
	ta.fake.down = true
	if code := ta.as("ana").do("GET", "/api/albums", nil, nil); code != 503 {
		t.Fatalf("account service down: %d", code)
	}
	ta.fake.down = false
	if code := ta.anonymous().do("GET", "/api/health", nil, nil); code != 200 {
		t.Fatalf("health: %d", code)
	}
}

func TestSessionCookieAndOrigin(t *testing.T) {
	ta := newTestApp(t, "ana")
	web := ta.anonymous()
	web.header = http.Header{"Cookie": {"nelsul_session=tok-ana"}}
	var me Person
	if code := web.do("GET", "/api/me", nil, &me); code != 200 || me.Handle != "ana" || me.Name != "Ana" {
		t.Fatalf("cookie login: %d %+v", code, me)
	}
	body := map[string]any{"kind": "trip", "title": "Praia"}
	web.header.Set("Origin", "https://evil.nelsul.com")
	if code := web.do("POST", "/api/albums", body, nil); code != 403 {
		t.Fatalf("other origin: %d", code)
	}
	web.header.Set("Origin", "https://albums.nelsul.com")
	if code := web.do("POST", "/api/albums", body, nil); code != 201 {
		t.Fatalf("allowed origin: %d", code)
	}
	// The apps send no Origin.
	if code := ta.as("ana").do("POST", "/api/albums", body, nil); code != 201 {
		t.Fatalf("app: %d", code)
	}
}

func TestAlbumLifecycle(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla")
	ana, bruno, carla := ta.as("ana"), ta.as("bruno"), ta.as("carla")

	var e apiError
	if code := ana.do("POST", "/api/albums", map[string]any{"kind": "trip", "title": ""}, &e); code != 400 || e.Error != "Dê um nome ao álbum." {
		t.Fatalf("empty title: %d %q", code, e.Error)
	}
	if code := ana.do("POST", "/api/albums", map[string]any{"kind": "trip", "title": "x", "color": "red"}, nil); code != 400 {
		t.Fatalf("unknown field: %d", code)
	}

	var al Album
	code := ana.do("POST", "/api/albums", map[string]any{
		"kind": "trip", "title": " Praia do Rosa ", "place": "Imbituba, SC", "starts_on": "2027-01-12", "ends_on": "2027-01-18",
	}, &al)
	if code != 201 || al.Title != "Praia do Rosa" || al.Role != "owner" || al.MemberCount != 1 ||
		al.StartsOn == nil || *al.StartsOn != "2027-01-12" || len(al.InviteCode) != inviteCodeLen {
		t.Fatalf("create: %d %+v", code, al)
	}
	path := "/api/albums/" + al.ID

	// Outsiders can't see it, and it looks the same as an album that doesn't exist.
	if code := bruno.do("GET", path, nil, &e); code != 404 || e.Error != "Álbum não encontrado." {
		t.Fatalf("outsider get: %d %q", code, e.Error)
	}
	if code := bruno.do("GET", "/api/albums/00000000-0000-4000-8000-999999999999", nil, nil); code != 404 {
		t.Fatalf("missing album: %d", code)
	}
	if code := bruno.do("GET", "/api/albums/not-a-uuid", nil, nil); code != 404 {
		t.Fatalf("bad id: %d", code)
	}

	// Bruno sees the invite, then joins with the code as typed.
	var pv InvitePreview
	if code := bruno.do("GET", "/api/invites/"+strings.ToLower(al.InviteCode), nil, &pv); code != 200 ||
		pv.AlbumID != al.ID || pv.Owner.Handle != "ana" || pv.IsMember || pv.MemberCount != 1 {
		t.Fatalf("preview: %d %+v", code, pv)
	}
	joinApproved(t, ta, "ana", "bruno", al.ID, al.InviteCode)
	var joined Album
	if code := bruno.do("POST", "/api/invites/"+al.InviteCode+"/join", nil, &joined); code != 200 || joined.MemberCount != 2 || joined.Role != "member" {
		t.Fatalf("join twice: %d %+v", code, joined)
	}
	if code := bruno.do("GET", "/api/invites/"+al.InviteCode, nil, &pv); code != 200 || !pv.IsMember {
		t.Fatalf("preview as member: %d %+v", code, pv)
	}
	if code := bruno.do("GET", "/api/invites/NOPE2345", nil, &e); code != 404 || e.Error != "Convite inválido ou expirado." {
		t.Fatalf("bad code: %d %q", code, e.Error)
	}

	// Lists.
	var list []Album
	if code := bruno.do("GET", "/api/albums", nil, &list); code != 200 || len(list) != 1 || list[0].ID != al.ID {
		t.Fatalf("bruno's albums: %d %+v", code, list)
	}
	var members []Member
	if code := bruno.do("GET", path+"/members", nil, &members); code != 200 || len(members) != 2 ||
		members[0].Handle != "ana" || members[0].Role != "owner" || members[1].Handle != "bruno" {
		t.Fatalf("members: %d %+v", code, members)
	}

	// Only the owner edits. Fields not sent stay; null clears a date.
	if code := bruno.do("PATCH", path, map[string]any{"title": "Outro"}, &e); code != 403 {
		t.Fatalf("member edit: %d", code)
	}
	var upd Album
	if code := ana.do("PATCH", path, map[string]any{"title": "Rosa 2027", "ends_on": nil}, &upd); code != 200 ||
		upd.Title != "Rosa 2027" || upd.Place != "Imbituba, SC" || upd.EndsOn != nil || upd.StartsOn == nil {
		t.Fatalf("edit: %d %+v", code, upd)
	}
	if code := ana.do("PATCH", path, map[string]any{"ends_on": "2027-01-01"}, &e); code != 400 || e.Error != "O fim não pode ser antes do começo." {
		t.Fatalf("edit backwards: %d %q", code, e.Error)
	}
	if code := ana.do("PATCH", path, map[string]any{"invite_code": "X"}, nil); code != 400 {
		t.Fatalf("edit unknown field: %d", code)
	}

	// A new code stops the old one; people already in stay.
	var nc struct {
		InviteCode string `json:"invite_code"`
	}
	if code := bruno.do("POST", path+"/invite-code", nil, nil); code != 403 {
		t.Fatalf("member new code: %d", code)
	}
	if code := ana.do("POST", path+"/invite-code", nil, &nc); code != 200 || nc.InviteCode == al.InviteCode || len(nc.InviteCode) != inviteCodeLen {
		t.Fatalf("new code: %d %+v", code, nc)
	}
	if code := carla.do("POST", "/api/invites/"+al.InviteCode+"/join", nil, nil); code != 404 {
		t.Fatalf("old code: %d", code)
	}
	joinApproved(t, ta, "ana", "carla", al.ID, nc.InviteCode)

	// Leaving and removing people.
	ids := map[string]string{}
	if code := ana.do("GET", path+"/members", nil, &members); code != 200 || len(members) != 3 {
		t.Fatalf("members: %d %+v", code, members)
	}
	for _, m := range members {
		ids[m.Handle] = m.ID
	}
	if code := bruno.do("DELETE", path+"/members/"+ids["carla"], nil, nil); code != 403 {
		t.Fatalf("member removes other: %d", code)
	}
	if code := ana.do("DELETE", path+"/members/"+ids["ana"], nil, &e); code != 400 {
		t.Fatalf("owner leaves: %d", code)
	}
	if code := bruno.do("DELETE", path+"/members/"+ids["bruno"], nil, nil); code != 204 {
		t.Fatalf("bruno leaves: %d", code)
	}
	if code := bruno.do("GET", path, nil, nil); code != 404 {
		t.Fatalf("bruno after leaving: %d", code)
	}
	if code := ana.do("DELETE", path+"/members/"+ids["carla"], nil, nil); code != 204 {
		t.Fatalf("owner removes carla: %d", code)
	}
	if code := ana.do("DELETE", path+"/members/"+ids["carla"], nil, nil); code != 404 {
		t.Fatalf("remove twice: %d", code)
	}

	// Deleting is for the owner, and it's gone for everyone.
	joinApproved(t, ta, "ana", "bruno", al.ID, nc.InviteCode)
	if code := bruno.do("DELETE", path, nil, nil); code != 403 {
		t.Fatalf("member deletes: %d", code)
	}
	if code := ana.do("DELETE", path, nil, nil); code != 204 {
		t.Fatalf("delete: %d", code)
	}
	if code := bruno.do("GET", "/api/albums", nil, &list); code != 200 || len(list) != 0 {
		t.Fatalf("after delete: %d %+v", code, list)
	}
}

func TestProfileCopy(t *testing.T) {
	ta := newTestApp(t, "ana")
	ana := ta.as("ana")
	var me Person
	ana.do("GET", "/api/me", nil, &me)
	// The person changes their name at the account service.
	ta.fake.people["ana"].Name = "Ana Lima"
	ta.fake.people["ana"].UpdatedAt = ta.fake.people["ana"].UpdatedAt.Add(1)
	var again Person
	if code := ana.do("POST", "/api/me/sync", nil, &again); code != 200 || again.Name != "Ana Lima" || again.ID != me.ID {
		t.Fatalf("sync: %d %+v (was %+v)", code, again, me)
	}
}
