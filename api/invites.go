package main

import (
	"context"
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
)

// Getting into an album takes two people:
//   - the owner invites a friend, who accepts or declines (album_invites);
//   - someone with the code or the QR asks to join, and the owner approves or declines (album_requests).
// Meanwhile they see only the album's cover, its name, its dates and who the owner is (InvitePreview),
// never its photos or its people.

// InvitePreview is what someone outside the album sees: enough to recognize the event.
type InvitePreview struct {
	AlbumID     string  `json:"album_id"`
	Kind        string  `json:"kind"`
	Title       string  `json:"title"`
	Place       string  `json:"place"`
	StartsOn    *string `json:"starts_on"`
	EndsOn      *string `json:"ends_on"`
	MemberCount int     `json:"member_count"`
	Owner       Person  `json:"owner"`
	IsMember    bool    `json:"is_member"`
	// CoverURL is the chosen cover, else the newest photo (signed), or empty.
	CoverURL string `json:"cover_url,omitempty"`
	// State is where I stand: member, invited (waiting for my answer), requested (waiting for the
	// owner), or "" (nothing yet).
	State string `json:"state"`
	// For my waiting list: who invited me, and since when I've been waiting.
	InvitedBy *Person    `json:"invited_by,omitempty"`
	Since     *time.Time `json:"since,omitempty"`

	coverObject string
}

// previewCols and previewFrom select an InvitePreview of album a for the user $1.
const previewCols = `a.id, a.kind, a.title, a.place, a.starts_on::text, a.ends_on::text,
	(SELECT count(*) FROM album_members x WHERE x.album_id = a.id),
	u.id, u.name, u.handle, u.avatar_url,
	CASE WHEN EXISTS (SELECT 1 FROM album_members x WHERE x.album_id = a.id AND x.user_id = $1) THEN 'member'
		WHEN EXISTS (SELECT 1 FROM album_invites x WHERE x.album_id = a.id AND x.user_id = $1) THEN 'invited'
		WHEN EXISTS (SELECT 1 FROM album_requests x WHERE x.album_id = a.id AND x.user_id = $1) THEN 'requested'
		ELSE '' END,
	coalesce(nullif(a.cover_key, ''),
		(SELECT coalesce(nullif(c.display_key, ''), nullif(c.poster_key, ''), nullif(c.thumb_key, ''), c.preview_key)
			FROM media c WHERE c.id = a.cover_media_id),
		(SELECT coalesce(nullif(c.display_key, ''), nullif(c.poster_key, ''), nullif(c.thumb_key, ''), c.preview_key)
			FROM media c WHERE c.album_id = a.id AND c.status = 'ready'
				AND (c.display_key <> '' OR c.poster_key <> '' OR c.thumb_key <> '' OR c.preview_key <> '')
			ORDER BY coalesce(c.taken_at, c.created_at) DESC, c.id DESC LIMIT 1),
		'')`

const previewFrom = ` FROM albums a
	JOIN album_members o ON o.album_id = a.id AND o.role = 'owner'
	JOIN users u ON u.id = o.user_id`

func scanPreview(row pgx.Row, extra ...any) (InvitePreview, error) {
	var p InvitePreview
	dest := []any{&p.AlbumID, &p.Kind, &p.Title, &p.Place, &p.StartsOn, &p.EndsOn, &p.MemberCount,
		&p.Owner.ID, &p.Owner.Name, &p.Owner.Handle, &p.Owner.AvatarURL, &p.State, &p.coverObject}
	err := row.Scan(append(dest, extra...)...)
	p.IsMember = p.State == "member"
	return p, err
}

func (a *App) signPreview(ctx context.Context, p *InvitePreview) error {
	if p.coverObject == "" {
		return nil
	}
	u, err := a.store.GetURL(ctx, p.coverObject)
	p.CoverURL = u
	return err
}

// previewByCode is the album of an invite code as the user sees it, or nil.
func (a *App) previewByCode(ctx context.Context, code, me string) (*InvitePreview, error) {
	p, err := scanPreview(a.db.QueryRow(ctx, `SELECT `+previewCols+previewFrom+` WHERE a.invite_code = $2`, me, code))
	if isNoRows(err) {
		return nil, nil
	}
	if err == nil {
		err = a.signPreview(ctx, &p)
	}
	return &p, err
}

func (a *App) handleInvitePreview(w http.ResponseWriter, r *http.Request) {
	p, err := a.previewByCode(r.Context(), normalizeInviteCode(chi.URLParam(r, "code")), currentUser(r.Context()))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if p == nil {
		writeError(w, 404, "Convite inválido ou expirado.")
		return
	}
	writeJSON(w, 200, p)
}

// handleJoin is the code or the QR: someone already in gets the album; someone invited is let in
// (the owner already said yes); anyone else asks the owner, and gets 202 with the preview.
func (a *App) handleJoin(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	me := currentUser(ctx)
	p, err := a.previewByCode(ctx, normalizeInviteCode(chi.URLParam(r, "code")), me)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if p == nil {
		writeError(w, 404, "Convite inválido ou expirado.")
		return
	}
	switch p.State {
	case "invited":
		if err := a.addMember(ctx, p.AlbumID, me); err != nil {
			a.serverError(w, r, err)
			return
		}
		a.notify(ctx, "joined", p.Owner.ID, me, p.AlbumID, nil, nil)
		fallthrough
	case "member":
		al, err := a.loadAlbum(ctx, p.AlbumID, me)
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		writeJSON(w, 200, al)
		return
	case "":
		tag, err := a.db.Exec(ctx, `INSERT INTO album_requests (album_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`, p.AlbumID, me)
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		if tag.RowsAffected() > 0 {
			a.notify(ctx, "request", p.Owner.ID, me, p.AlbumID, nil, nil)
		}
		p.State = "requested"
	}
	writeJSON(w, 202, p)
}

// addMember puts someone in the album and clears what they were waiting on.
func (a *App) addMember(ctx context.Context, albumID, userID string) error {
	return pgx.BeginFunc(ctx, a.db, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `INSERT INTO album_members (album_id, user_id, role) VALUES ($1, $2, 'member')
			ON CONFLICT (album_id, user_id) DO NOTHING`, albumID, userID); err != nil {
			return err
		}
		return clearWaiting(ctx, tx, albumID, userID)
	})
}

// clearWaiting drops someone's invite and request to an album, and the notifications about them.
func clearWaiting(ctx context.Context, tx pgx.Tx, albumID, userID string) error {
	for _, q := range []string{
		`DELETE FROM album_invites WHERE album_id = $1 AND user_id = $2`,
		`DELETE FROM album_requests WHERE album_id = $1 AND user_id = $2`,
		`DELETE FROM notifications WHERE album_id = $1 AND kind = 'invite' AND user_id = $2`,
		`DELETE FROM notifications WHERE album_id = $1 AND kind = 'request' AND actor_id = $2`,
	} {
		if _, err := tx.Exec(ctx, q, albumID, userID); err != nil {
			return err
		}
	}
	return nil
}

func (a *App) dropWaiting(ctx context.Context, albumID, userID string) error {
	return pgx.BeginFunc(ctx, a.db, func(tx pgx.Tx) error { return clearWaiting(ctx, tx, albumID, userID) })
}

// handleWaiting is my side: albums I was invited to and albums I asked to join, newest first.
func (a *App) handleWaiting(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	rows, err := a.db.Query(ctx, `WITH mine AS (
			SELECT album_id, created_at, invited_by FROM album_invites WHERE user_id = $1
			UNION ALL
			SELECT album_id, created_at, NULL FROM album_requests WHERE user_id = $1)
		SELECT `+previewCols+`, w.created_at, ib.id, ib.name, ib.handle, ib.avatar_url`+previewFrom+`
		JOIN mine w ON w.album_id = a.id
		LEFT JOIN users ib ON ib.id = w.invited_by
		ORDER BY w.created_at DESC`, currentUser(ctx))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	defer rows.Close()
	out := []InvitePreview{}
	for rows.Next() {
		var since time.Time
		var ibID, ibName, ibHandle, ibAvatar *string
		p, err := scanPreview(rows, &since, &ibID, &ibName, &ibHandle, &ibAvatar)
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		p.Since = &since
		if ibID != nil {
			p.InvitedBy = &Person{ID: *ibID, Name: *ibName, Handle: *ibHandle, AvatarURL: *ibAvatar}
		}
		if err := a.signPreview(ctx, &p); err != nil {
			a.serverError(w, r, err)
			return
		}
		out = append(out, p)
	}
	if err := rows.Err(); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, out)
}

// waitingAlbum reads the album id of a URL I'm invited to or asked to join, or writes a 404.
func (a *App) waitingAlbum(w http.ResponseWriter, r *http.Request, table string) (string, bool) {
	id, ok := pathID(w, r, "id")
	if !ok {
		return "", false
	}
	var found bool
	if err := a.db.QueryRow(r.Context(), `SELECT EXISTS (SELECT 1 FROM `+table+` WHERE album_id = $1 AND user_id = $2)`,
		id, currentUser(r.Context())).Scan(&found); err != nil {
		a.serverError(w, r, err)
		return "", false
	}
	if !found {
		writeError(w, 404, "Esse convite não existe mais.")
		return "", false
	}
	return id, true
}

// handleAcceptInvite: I'm in, and the album comes back.
func (a *App) handleAcceptInvite(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	id, ok := a.waitingAlbum(w, r, "album_invites")
	if !ok {
		return
	}
	me := currentUser(ctx)
	if err := a.addMember(ctx, id, me); err != nil {
		a.serverError(w, r, err)
		return
	}
	var owner string
	if a.db.QueryRow(ctx, `SELECT user_id FROM album_members WHERE album_id = $1 AND role = 'owner'`, id).Scan(&owner) == nil {
		a.notify(ctx, "joined", owner, me, id, nil, nil)
	}
	al, err := a.loadAlbum(ctx, id, me)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, al)
}

// handleDeclineInvite and handleWithdrawRequest: I don't want in (or not anymore). Nobody is told.
func (a *App) handleDeclineInvite(w http.ResponseWriter, r *http.Request) {
	a.dropMine(w, r, "album_invites")
}

func (a *App) handleWithdrawRequest(w http.ResponseWriter, r *http.Request) {
	a.dropMine(w, r, "album_requests")
}

func (a *App) dropMine(w http.ResponseWriter, r *http.Request, table string) {
	id, ok := a.waitingAlbum(w, r, table)
	if !ok {
		return
	}
	if err := a.dropWaiting(r.Context(), id, currentUser(r.Context())); err != nil {
		a.serverError(w, r, err)
		return
	}
	w.WriteHeader(204)
}

// Waiting is someone the owner invited, or someone asking to join.
type Waiting struct {
	Person
	InvitedBy *Person   `json:"invited_by,omitempty"`
	Since     time.Time `json:"since"`
}

// handleListWaiting is the owner's side: who was invited and hasn't answered, and who asks to join.
func (a *App) handleListWaiting(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	ctx := r.Context()
	out := map[string][]Waiting{"invited": {}, "requests": {}}
	for key, q := range map[string]string{
		"invited": `SELECT u.id, u.name, u.handle, u.avatar_url, w.created_at, b.id, b.name, b.handle, b.avatar_url
			FROM album_invites w JOIN users u ON u.id = w.user_id JOIN users b ON b.id = w.invited_by
			WHERE w.album_id = $1 ORDER BY w.created_at DESC`,
		"requests": `SELECT u.id, u.name, u.handle, u.avatar_url, w.created_at, NULL, NULL, NULL, NULL
			FROM album_requests w JOIN users u ON u.id = w.user_id
			WHERE w.album_id = $1 ORDER BY w.created_at`,
	} {
		rows, err := a.db.Query(ctx, q, al.ID)
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		for rows.Next() {
			var x Waiting
			var bID, bName, bHandle, bAvatar *string
			if err := rows.Scan(&x.ID, &x.Name, &x.Handle, &x.AvatarURL, &x.Since, &bID, &bName, &bHandle, &bAvatar); err != nil {
				rows.Close()
				a.serverError(w, r, err)
				return
			}
			if bID != nil {
				x.InvitedBy = &Person{ID: *bID, Name: *bName, Handle: *bHandle, AvatarURL: *bAvatar}
			}
			out[key] = append(out[key], x)
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			a.serverError(w, r, err)
			return
		}
	}
	writeJSON(w, 200, out)
}

// handleInvite: the owner invites someone by their account id (friends come from the account
// service). Someone who already asked to join is let in at once.
func (a *App) handleInvite(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	var in struct {
		AccountID string `json:"account_id"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	ctx := r.Context()
	if !uuidRe.MatchString(in.AccountID) {
		writeError(w, 400, "Escolha quem convidar.")
		return
	}
	acc, err := a.accounts.ByID(ctx, in.AccountID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if acc == nil {
		writeError(w, 404, "Essa pessoa não foi encontrada.")
		return
	}
	who, err := a.linkUser(ctx, *acc)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	me := currentUser(ctx)
	var state string
	if err := a.db.QueryRow(ctx, `SELECT CASE
			WHEN EXISTS (SELECT 1 FROM album_members WHERE album_id = $1 AND user_id = $2) THEN 'member'
			WHEN EXISTS (SELECT 1 FROM album_requests WHERE album_id = $1 AND user_id = $2) THEN 'requested'
			ELSE '' END`, al.ID, who).Scan(&state); err != nil {
		a.serverError(w, r, err)
		return
	}
	switch state {
	case "member":
		writeError(w, 409, "Essa pessoa já está no álbum.")
		return
	case "requested":
		if err := a.addMember(ctx, al.ID, who); err != nil {
			a.serverError(w, r, err)
			return
		}
		a.notify(ctx, "approved", who, me, al.ID, nil, nil)
		state = "member"
	default:
		tag, err := a.db.Exec(ctx, `INSERT INTO album_invites (album_id, user_id, invited_by) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`, al.ID, who, me)
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		if tag.RowsAffected() > 0 {
			a.notify(ctx, "invite", who, me, al.ID, nil, nil)
		}
		state = "invited"
	}
	p, err := a.loadPerson(ctx, who)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, map[string]any{"person": p, "state": state})
}

// handleCancelInvite: the owner takes an unanswered invite back.
func (a *App) handleCancelInvite(w http.ResponseWriter, r *http.Request) {
	a.ownerDrop(w, r, "album_invites", "Esse convite não existe mais.")
}

// handleDeclineRequest: the owner says no. The person isn't told; they can ask again.
func (a *App) handleDeclineRequest(w http.ResponseWriter, r *http.Request) {
	a.ownerDrop(w, r, "album_requests", "Esse pedido não existe mais.")
}

func (a *App) ownerDrop(w http.ResponseWriter, r *http.Request, table, gone string) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	target, ok := pathID(w, r, "userId")
	if !ok {
		return
	}
	ctx := r.Context()
	var found bool
	if err := a.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM `+table+` WHERE album_id = $1 AND user_id = $2)`, al.ID, target).Scan(&found); err != nil {
		a.serverError(w, r, err)
		return
	}
	if !found {
		writeError(w, 404, gone)
		return
	}
	if err := a.dropWaiting(ctx, al.ID, target); err != nil {
		a.serverError(w, r, err)
		return
	}
	w.WriteHeader(204)
}

// handleApproveRequest: the owner lets them in, and they're told.
func (a *App) handleApproveRequest(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	target, ok := pathID(w, r, "userId")
	if !ok {
		return
	}
	ctx := r.Context()
	var found bool
	if err := a.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM album_requests WHERE album_id = $1 AND user_id = $2)`, al.ID, target).Scan(&found); err != nil {
		a.serverError(w, r, err)
		return
	}
	if !found {
		writeError(w, 404, "Esse pedido não existe mais.")
		return
	}
	if err := a.addMember(ctx, al.ID, target); err != nil {
		a.serverError(w, r, err)
		return
	}
	a.notify(ctx, "approved", target, currentUser(ctx), al.ID, nil, nil)
	var m Member
	if err := a.db.QueryRow(ctx, `SELECT u.id, u.name, u.handle, u.avatar_url, m.role, m.joined_at
		FROM album_members m JOIN users u ON u.id = m.user_id WHERE m.album_id = $1 AND m.user_id = $2`, al.ID, target).Scan(
		&m.ID, &m.Name, &m.Handle, &m.AvatarURL, &m.Role, &m.JoinedAt); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, m)
}
