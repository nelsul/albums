package main

import (
	"net/http"
	"time"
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
