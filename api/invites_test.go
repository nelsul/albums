package main

import (
	"testing"
)

// userID is someone's Albums id (they open the app once first).
func userID(t *testing.T, ta *testApp, who string) string {
	t.Helper()
	var p Person
	if code := ta.as(who).do("GET", "/api/me", nil, &p); code != 200 {
		t.Fatalf("me %s: %d", who, code)
	}
	return p.ID
}

// joinApproved puts who in the album the way the apps do: they ask with the code, the owner approves.
func joinApproved(t *testing.T, ta *testApp, owner, who, albumID, code string) {
	t.Helper()
	var p InvitePreview
	if c := ta.as(who).do("POST", "/api/invites/"+code+"/join", nil, &p); c != 202 || p.State != "requested" {
		t.Fatalf("%s asks: %d %+v", who, c, p)
	}
	if c := ta.as(owner).do("POST", "/api/albums/"+albumID+"/requests/"+userID(t, ta, who)+"/approve", nil, nil); c != 200 {
		t.Fatalf("%s approves %s: %d", owner, who, c)
	}
}

type waitingList struct {
	Invited  []Waiting `json:"invited"`
	Requests []Waiting `json:"requests"`
}

func TestJoinRequests(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla")
	var al Album
	ta.as("ana").do("POST", "/api/albums", map[string]any{"kind": "trip", "title": "Praia"}, &al)
	path := "/api/albums/" + al.ID
	md := upload(t, ta, "ana", path, 1000, nil)
	drain(t, ta)
	bruno := ta.as("bruno")

	// The code asks the owner; meanwhile bruno sees only the cover and who owns it.
	var p InvitePreview
	if code := bruno.do("POST", "/api/invites/"+al.InviteCode+"/join", nil, &p); code != 202 ||
		p.State != "requested" || p.IsMember || p.Owner.Handle != "ana" || p.CoverURL == "" || p.Title != "Praia" {
		t.Fatalf("ask: %d %+v", code, p)
	}
	if code := bruno.do("POST", "/api/invites/"+al.InviteCode+"/join", nil, &p); code != 202 {
		t.Fatalf("ask twice: %d", code)
	}
	for _, u := range []string{path, path + "/media", path + "/members", "/api/media/" + md.ID} {
		if code := bruno.do("GET", u, nil, nil); code != 404 {
			t.Fatalf("waiting reads %s: %d", u, code)
		}
	}
	var mine []InvitePreview
	if code := bruno.do("GET", "/api/albums/waiting", nil, &mine); code != 200 || len(mine) != 1 ||
		mine[0].State != "requested" || mine[0].Since == nil || mine[0].CoverURL == "" || mine[0].InvitedBy != nil {
		t.Fatalf("bruno waiting: %d %+v", code, mine)
	}
	var list []Album
	if bruno.do("GET", "/api/albums", nil, &list); len(list) != 0 {
		t.Fatalf("waiting album listed as mine: %+v", list)
	}

	// Only the owner sees and answers requests.
	if code := bruno.do("GET", path+"/invites", nil, nil); code != 404 {
		t.Fatalf("outsider sees requests: %d", code)
	}
	var w waitingList
	if code := ta.as("ana").do("GET", path+"/invites", nil, &w); code != 200 || len(w.Requests) != 1 || w.Requests[0].Handle != "bruno" || len(w.Invited) != 0 {
		t.Fatalf("ana's requests: %d %+v", code, w)
	}

	// Declined: gone, nobody is told, and bruno can ask again.
	if code := ta.as("ana").do("DELETE", path+"/requests/"+w.Requests[0].ID, nil, nil); code != 204 {
		t.Fatalf("decline: %d", code)
	}
	if code := ta.as("ana").do("DELETE", path+"/requests/"+w.Requests[0].ID, nil, nil); code != 404 {
		t.Fatalf("decline twice: %d", code)
	}
	if bruno.do("GET", "/api/albums/waiting", nil, &mine); len(mine) != 0 {
		t.Fatalf("after decline: %+v", mine)
	}
	// Bruno withdraws his own.
	bruno.do("POST", "/api/invites/"+al.InviteCode+"/join", nil, nil)
	if code := bruno.do("DELETE", path+"/request", nil, nil); code != 204 {
		t.Fatalf("withdraw: %d", code)
	}
	if code := bruno.do("DELETE", path+"/request", nil, nil); code != 404 {
		t.Fatalf("withdraw twice: %d", code)
	}

	// Approved: in, with the whole album.
	joinApproved(t, ta, "ana", "bruno", al.ID, al.InviteCode)
	if code := bruno.do("GET", path+"/media", nil, nil); code != 200 {
		t.Fatalf("member reads: %d", code)
	}
	if code := ta.as("ana").do("POST", path+"/requests/"+userID(t, ta, "bruno")+"/approve", nil, nil); code != 404 {
		t.Fatalf("approve twice: %d", code)
	}
	// Members can't approve.
	ta.as("carla").do("POST", "/api/invites/"+al.InviteCode+"/join", nil, nil)
	if code := bruno.do("POST", path+"/requests/"+userID(t, ta, "carla")+"/approve", nil, nil); code != 403 {
		t.Fatalf("member approves: %d", code)
	}
}

func TestInvites(t *testing.T) {
	ta := newTestApp(t, "ana", "bruno", "carla")
	var al Album
	ta.as("ana").do("POST", "/api/albums", map[string]any{"kind": "trip", "title": "Praia"}, &al)
	path := "/api/albums/" + al.ID
	brunoAcc := ta.fake.people["bruno"].ID
	carlaAcc := ta.fake.people["carla"].ID

	// The owner invites by account id, even someone who never opened Albums.
	var res struct {
		Person Person `json:"person"`
		State  string `json:"state"`
	}
	if code := ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": brunoAcc}, &res); code != 200 ||
		res.State != "invited" || res.Person.Handle != "bruno" {
		t.Fatalf("invite: %d %+v", code, res)
	}
	ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": brunoAcc}, nil) // twice: one
	if code := ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": "00000000-0000-4000-8000-999999999999"}, nil); code != 404 {
		t.Fatalf("unknown account: %d", code)
	}
	if code := ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": "nope"}, nil); code != 400 {
		t.Fatalf("bad account: %d", code)
	}

	// Bruno is told (though not in the album yet), and finds it waiting for his answer.
	var l notifList
	if ta.as("bruno").do("GET", "/api/notifications", nil, &l); l.Unread != 1 || len(l.Items) != 1 ||
		l.Items[0].Kind != "invite" || l.Items[0].Text != "Ana te convidou para o álbum Praia." {
		t.Fatalf("bruno told: %+v", l)
	}
	var mine []InvitePreview
	if ta.as("bruno").do("GET", "/api/albums/waiting", nil, &mine); len(mine) != 1 || mine[0].State != "invited" ||
		mine[0].InvitedBy == nil || mine[0].InvitedBy.Handle != "ana" {
		t.Fatalf("bruno waiting: %+v", mine)
	}
	var w waitingList
	if ta.as("ana").do("GET", path+"/invites", nil, &w); len(w.Invited) != 1 || w.Invited[0].Handle != "bruno" {
		t.Fatalf("ana's invited: %+v", w)
	}

	// Accepting: in, and the invite and its notification are gone.
	var got Album
	if code := ta.as("bruno").do("POST", path+"/invite/accept", nil, &got); code != 200 || got.Role != "member" || got.MemberCount != 2 {
		t.Fatalf("accept: %d %+v", code, got)
	}
	if code := ta.as("bruno").do("POST", path+"/invite/accept", nil, nil); code != 404 {
		t.Fatalf("accept twice: %d", code)
	}
	if ta.as("bruno").do("GET", "/api/notifications", nil, &l); len(l.Items) != 0 {
		t.Fatalf("invite notification left: %+v", l)
	}
	if ta.as("ana").do("GET", "/api/notifications", nil, &l); len(l.Items) != 1 || l.Items[0].Kind != "joined" {
		t.Fatalf("ana told bruno joined: %+v", l)
	}
	if code := ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": brunoAcc}, nil); code != 409 {
		t.Fatalf("invite a member: %d", code)
	}
	// Members don't invite.
	if code := ta.as("bruno").do("POST", path+"/invites", map[string]any{"account_id": carlaAcc}, nil); code != 403 {
		t.Fatalf("member invites: %d", code)
	}

	// Declining, and the owner taking one back.
	ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": carlaAcc}, nil)
	if code := ta.as("carla").do("POST", path+"/invite/decline", nil, nil); code != 204 {
		t.Fatalf("decline: %d", code)
	}
	if ta.as("carla").do("GET", "/api/albums/waiting", nil, &mine); len(mine) != 0 {
		t.Fatalf("after decline: %+v", mine)
	}
	ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": carlaAcc}, nil)
	if code := ta.as("ana").do("DELETE", path+"/invites/"+userID(t, ta, "carla"), nil, nil); code != 204 {
		t.Fatalf("cancel: %d", code)
	}
	if ta.as("carla").do("GET", "/api/notifications", nil, &l); len(l.Items) != 0 {
		t.Fatalf("cancelled invite still told: %+v", l)
	}

	// Invited people with the code go straight in; asking first then being invited lets them in too.
	ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": carlaAcc}, nil)
	if code := ta.as("carla").do("POST", "/api/invites/"+al.InviteCode+"/join", nil, &got); code != 200 || got.Role != "member" {
		t.Fatalf("invited joins with code: %d %+v", code, got)
	}
	ta.as("ana").do("DELETE", path+"/members/"+userID(t, ta, "carla"), nil, nil)
	ta.as("carla").do("POST", "/api/invites/"+al.InviteCode+"/join", nil, nil)
	if code := ta.as("ana").do("POST", path+"/invites", map[string]any{"account_id": carlaAcc}, &res); code != 200 || res.State != "member" {
		t.Fatalf("invite who asked: %d %+v", code, res)
	}
}
