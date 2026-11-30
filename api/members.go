package main

import (
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
)

// Member is someone in an album.
type Member struct {
	Person
	Role     string    `json:"role"`
	JoinedAt time.Time `json:"joined_at"`
}

func (a *App) handleListMembers(w http.ResponseWriter, r *http.Request) {
	al, ok := a.memberAlbum(w, r)
	if !ok {
		return
	}
	rows, err := a.db.Query(r.Context(), `SELECT u.id, u.name, u.handle, u.avatar_url, m.role, m.joined_at
		FROM album_members m JOIN users u ON u.id = m.user_id
		WHERE m.album_id = $1
		ORDER BY m.role = 'owner' DESC, m.joined_at`, al.ID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	defer rows.Close()
	out := []Member{}
	for rows.Next() {
		var m Member
		if err := rows.Scan(&m.ID, &m.Name, &m.Handle, &m.AvatarURL, &m.Role, &m.JoinedAt); err != nil {
			a.serverError(w, r, err)
			return
		}
		out = append(out, m)
	}
	if err := rows.Err(); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, out)
}

// handleRemoveMember lets the owner take someone out, and anyone leave by removing
// themselves. The owner can't leave: they delete the album instead.
func (a *App) handleRemoveMember(w http.ResponseWriter, r *http.Request) {
	al, ok := a.memberAlbum(w, r)
	if !ok {
		return
	}
	target, ok := pathID(w, r, "userId")
	if !ok {
		return
	}
	me := currentUser(r.Context())
	switch {
	case target == me && al.Role == "owner":
		writeError(w, 400, "Quem criou o álbum não pode sair. Você pode apagar o álbum.")
		return
	case target != me && al.Role != "owner":
		writeError(w, 403, "Só quem criou o álbum pode tirar pessoas.")
		return
	}
	tag, err := a.db.Exec(r.Context(), `DELETE FROM album_members WHERE album_id = $1 AND user_id = $2 AND role = 'member'`, al.ID, target)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if tag.RowsAffected() == 0 {
		writeError(w, 404, "Essa pessoa não está no álbum.")
		return
	}
	// What they were told about this album goes with them.
	if _, err := a.db.Exec(r.Context(), `DELETE FROM notifications WHERE album_id = $1 AND user_id = $2`, al.ID, target); err != nil {
		a.log.Warn("drop notifications", "err", err)
	}
	w.WriteHeader(204)
}

// InvitePreview is what someone sees before joining: enough to recognize the event.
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
}

func (a *App) handleInvitePreview(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	code := normalizeInviteCode(chi.URLParam(r, "code"))
	var p InvitePreview
	err := a.db.QueryRow(ctx, `SELECT a.id, a.kind, a.title, a.place, a.starts_on::text, a.ends_on::text,
			(SELECT count(*) FROM album_members x WHERE x.album_id = a.id),
			u.id, u.name, u.handle, u.avatar_url,
			EXISTS (SELECT 1 FROM album_members x WHERE x.album_id = a.id AND x.user_id = $2)
		FROM albums a
		JOIN album_members o ON o.album_id = a.id AND o.role = 'owner'
		JOIN users u ON u.id = o.user_id
		WHERE a.invite_code = $1`, code, currentUser(ctx)).Scan(
		&p.AlbumID, &p.Kind, &p.Title, &p.Place, &p.StartsOn, &p.EndsOn, &p.MemberCount,
		&p.Owner.ID, &p.Owner.Name, &p.Owner.Handle, &p.Owner.AvatarURL, &p.IsMember)
	if isNoRows(err) {
		writeError(w, 404, "Convite inválido ou expirado.")
		return
	}
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, p)
}

// handleJoin adds the current person to the album of a code. Joining twice is fine.
func (a *App) handleJoin(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	code := normalizeInviteCode(chi.URLParam(r, "code"))
	me := currentUser(ctx)
	var albumID string
	err := a.db.QueryRow(ctx, `SELECT id FROM albums WHERE invite_code = $1`, code).Scan(&albumID)
	if isNoRows(err) {
		writeError(w, 404, "Convite inválido ou expirado.")
		return
	}
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	tag, err := a.db.Exec(ctx, `INSERT INTO album_members (album_id, user_id, role) VALUES ($1, $2, 'member')
		ON CONFLICT (album_id, user_id) DO NOTHING`, albumID, me)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if tag.RowsAffected() > 0 {
		var owner string
		if a.db.QueryRow(ctx, `SELECT user_id FROM album_members WHERE album_id = $1 AND role = 'owner'`, albumID).Scan(&owner) == nil {
			a.notify(ctx, "joined", owner, me, albumID, nil, nil)
		}
	}
	al, err := a.loadAlbum(ctx, albumID, me)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, al)
}
