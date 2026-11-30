package main

import (
	"context"
	"fmt"
	"net/http"
	"strconv"
	"time"
	"unicode/utf8"
)

// Notifications: what happened that someone should know, in their albums.
//   - like: someone liked my photo (taken back with the like while unread);
//   - comment: someone commented on my photo;
//   - media: someone sent photos to an album I'm in. One row per sender and album, counting up while
//     unread and recent, so a batch of 40 photos is one notification, not 40;
//   - joined: someone joined my album;
//   - invite: someone invited me to an album (shown while I'm not in it yet);
//   - request: someone asks to join my album;
//   - approved: the owner let me in.
// Nobody is told about their own actions. The text is written here, in Portuguese, so both apps (and
// older versions of them) show new kinds right.

// mediaBatchWindow is how long new photos from the same person add up into one notification.
const mediaBatchWindow = 6 * time.Hour

// Notification is one item of someone's list.
type Notification struct {
	ID        string    `json:"id"`
	Kind      string    `json:"kind"`
	Text      string    `json:"text"`
	Actor     Person    `json:"actor"`
	AlbumID   string    `json:"album_id"`
	Album     string    `json:"album_title"`
	MediaID   *string   `json:"media_id"`
	ThumbURL  string    `json:"thumb_url,omitempty"`
	Count     int       `json:"count"`
	CreatedAt time.Time `json:"created_at"`
	Read      bool      `json:"read"`

	thumbKey string
	comment  string
}

func (n *Notification) write() {
	name := n.Actor.Name
	if name == "" {
		name = "Alguém"
	}
	switch n.Kind {
	case "like":
		n.Text = name + " curtiu sua foto em " + n.Album + "."
	case "comment":
		c := n.comment
		if utf8.RuneCountInString(c) > 80 {
			c = string([]rune(c)[:79]) + "…"
		}
		n.Text = name + " comentou na sua foto: “" + c + "”"
	case "media":
		if n.Count == 1 {
			n.Text = name + " enviou uma foto em " + n.Album + "."
		} else {
			n.Text = fmt.Sprintf("%s enviou %d fotos e vídeos em %s.", name, n.Count, n.Album)
		}
	case "joined":
		n.Text = name + " entrou no álbum " + n.Album + "."
	case "invite":
		n.Text = name + " te convidou para o álbum " + n.Album + "."
	case "request":
		n.Text = name + " pediu para entrar no álbum " + n.Album + "."
	case "approved":
		n.Text = name + " aprovou sua entrada no álbum " + n.Album + "."
	}
}

// notify records one notification; nothing when the actor is the recipient. Failures are only
// logged: a missing notification must never fail the like or the upload that caused it.
func (a *App) notify(ctx context.Context, kind, recipient, actor, albumID string, mediaID, commentID *string) {
	if recipient == actor {
		return
	}
	if _, err := a.db.Exec(ctx, `INSERT INTO notifications (user_id, kind, actor_id, album_id, media_id, comment_id) VALUES ($1, $2, $3, $4, $5, $6)`,
		recipient, kind, actor, albumID, mediaID, commentID); err != nil {
		a.log.Warn("notify", "kind", kind, "err", err)
	}
}

// notifyMedia tells everyone else in the album about a new photo, adding it to a recent unread one.
func (a *App) notifyMedia(ctx context.Context, albumID, uploader, mediaID string) {
	_, err := a.db.Exec(ctx, `
		WITH others AS (SELECT user_id FROM album_members WHERE album_id = $1 AND user_id <> $2),
		bumped AS (
			UPDATE notifications n SET count = n.count + 1, media_id = $3, created_at = now()
			FROM others o
			WHERE n.user_id = o.user_id AND n.kind = 'media' AND n.actor_id = $2 AND n.album_id = $1
				AND n.read_at IS NULL AND n.created_at > now() - $4::interval
			RETURNING n.user_id)
		INSERT INTO notifications (user_id, kind, actor_id, album_id, media_id)
		SELECT o.user_id, 'media', $2, $1, $3 FROM others o WHERE o.user_id NOT IN (SELECT user_id FROM bumped)`,
		albumID, uploader, mediaID, fmt.Sprintf("%d seconds", int(mediaBatchWindow.Seconds())))
	if err != nil {
		a.log.Warn("notify media", "err", err)
	}
}

// unnotifyLike takes back an unread like notification when the like is taken back.
func (a *App) unnotifyLike(ctx context.Context, actor, mediaID string) {
	if _, err := a.db.Exec(ctx, `DELETE FROM notifications WHERE kind = 'like' AND actor_id = $1 AND media_id = $2 AND read_at IS NULL`, actor, mediaID); err != nil {
		a.log.Warn("unnotify like", "err", err)
	}
}

const maxNotificationsPage = 50

// visibleNotification keeps notifications n from albums I'm in, and invites to albums I'm not in yet.
const visibleNotification = `(n.kind = 'invite' OR EXISTS (SELECT 1 FROM album_members am WHERE am.album_id = n.album_id AND am.user_id = n.user_id))`

// handleListNotifications is my list, newest first, only from albums I'm still in. ?before= pages.
func (a *App) handleListNotifications(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	me := currentUser(ctx)
	before := time.Now().Add(time.Hour)
	if s := r.URL.Query().Get("before"); s != "" {
		us, err := strconv.ParseInt(s, 10, 64)
		if err != nil {
			writeError(w, 400, "Requisição inválida.")
			return
		}
		before = time.UnixMicro(us)
	}
	rows, err := a.db.Query(ctx, `
		SELECT n.id, n.kind, u.id, u.name, u.handle, u.avatar_url, al.id, al.title, n.media_id::text,
			coalesce(nullif(m.thumb_key, ''), m.preview_key, ''), coalesce(c.body, ''), n.count, n.created_at, n.read_at IS NOT NULL
		FROM notifications n
		JOIN users u ON u.id = n.actor_id
		JOIN albums al ON al.id = n.album_id
		LEFT JOIN media m ON m.id = n.media_id
		LEFT JOIN media_comments c ON c.id = n.comment_id
		WHERE n.user_id = $1 AND n.created_at < $2 AND `+visibleNotification+`
		ORDER BY n.created_at DESC, n.id DESC
		LIMIT $3`, me, before, maxNotificationsPage+1)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	items := []Notification{}
	for rows.Next() {
		var n Notification
		if err := rows.Scan(&n.ID, &n.Kind, &n.Actor.ID, &n.Actor.Name, &n.Actor.Handle, &n.Actor.AvatarURL, &n.AlbumID, &n.Album,
			&n.MediaID, &n.thumbKey, &n.comment, &n.Count, &n.CreatedAt, &n.Read); err != nil {
			rows.Close()
			a.serverError(w, r, err)
			return
		}
		n.write()
		items = append(items, n)
	}
	rows.Close()
	if err := rows.Err(); err != nil {
		a.serverError(w, r, err)
		return
	}
	var next *string
	if len(items) > maxNotificationsPage {
		items = items[:maxNotificationsPage]
		c := strconv.FormatInt(items[len(items)-1].CreatedAt.UnixMicro(), 10)
		next = &c
	}
	for i := range items {
		if items[i].thumbKey != "" {
			u, err := a.store.GetURL(ctx, items[i].thumbKey)
			if err != nil {
				a.serverError(w, r, err)
				return
			}
			items[i].ThumbURL = u
		}
	}
	unread, err := a.unreadCount(ctx, me)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, map[string]any{"items": items, "next": next, "unread": unread})
}

func (a *App) unreadCount(ctx context.Context, me string) (int, error) {
	var n int
	err := a.db.QueryRow(ctx, `SELECT count(*) FROM notifications n
		WHERE n.user_id = $1 AND n.read_at IS NULL AND `+visibleNotification, me).Scan(&n)
	return n, err
}

func (a *App) handleUnreadNotifications(w http.ResponseWriter, r *http.Request) {
	n, err := a.unreadCount(r.Context(), currentUser(r.Context()))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, map[string]int{"unread": n})
}

// handleReadNotifications marks everything read (the apps call it when the list is opened).
func (a *App) handleReadNotifications(w http.ResponseWriter, r *http.Request) {
	if _, err := a.db.Exec(r.Context(), `UPDATE notifications SET read_at = now() WHERE user_id = $1 AND read_at IS NULL`, currentUser(r.Context())); err != nil {
		a.serverError(w, r, err)
		return
	}
	w.WriteHeader(204)
}
