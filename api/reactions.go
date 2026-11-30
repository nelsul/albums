package main

import (
	"context"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"
)

// Likes and comments. Anyone in the album can like and comment on its photos and videos. A
// comment can be deleted by its author, by whoever sent the photo, or by the album's owner.

const (
	maxCommentRunes = 1000
	// maxComments is the most a photo's comment list returns (oldest first). Plenty for an album.
	maxComments = 500
)

// Comment is one comment on a photo or video.
type Comment struct {
	ID        string    `json:"id"`
	MediaID   string    `json:"media_id"`
	Author    Person    `json:"author"`
	Body      string    `json:"body"`
	CreatedAt time.Time `json:"created_at"`
}

// withReactions fills like_count, liked and comment_count for a page of media, in one query.
func (a *App) withReactions(ctx context.Context, items []Media, viewer string) error {
	if len(items) == 0 {
		return nil
	}
	ids := make([]string, len(items))
	at := make(map[string]int, len(items))
	for i, md := range items {
		ids[i] = md.ID
		at[md.ID] = i
	}
	rows, err := a.db.Query(ctx, `SELECT m.id,
			(SELECT count(*) FROM media_likes l WHERE l.media_id = m.id),
			EXISTS (SELECT 1 FROM media_likes l WHERE l.media_id = m.id AND l.user_id = $2),
			(SELECT count(*) FROM media_comments c WHERE c.media_id = m.id)
		FROM media m WHERE m.id = ANY($1::uuid[])`, ids, viewer)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var id string
		var likes, comments int
		var liked bool
		if err := rows.Scan(&id, &likes, &liked, &comments); err != nil {
			return err
		}
		md := &items[at[id]]
		md.LikeCount, md.Liked, md.CommentCount = likes, liked, comments
	}
	return rows.Err()
}

// visibleMedia is memberMedia for reactions: the photo must be one the album can see.
func (a *App) visibleMedia(w http.ResponseWriter, r *http.Request) (*Media, *Album, bool) {
	md, al, ok := a.memberMedia(w, r)
	if !ok {
		return nil, nil, false
	}
	if md.Status != "ready" && md.previewKey == "" {
		writeError(w, 404, "Foto ou vídeo não encontrado.")
		return nil, nil, false
	}
	return md, al, true
}

type likeState struct {
	LikeCount int  `json:"like_count"`
	Liked     bool `json:"liked"`
}

// handleLike (PUT) and handleUnlike (DELETE) are idempotent and answer the new state.
func (a *App) handleLike(w http.ResponseWriter, r *http.Request)   { a.setLike(w, r, true) }
func (a *App) handleUnlike(w http.ResponseWriter, r *http.Request) { a.setLike(w, r, false) }

func (a *App) setLike(w http.ResponseWriter, r *http.Request, like bool) {
	md, _, ok := a.visibleMedia(w, r)
	if !ok {
		return
	}
	ctx := r.Context()
	me := currentUser(ctx)
	q := `DELETE FROM media_likes WHERE media_id = $1 AND user_id = $2`
	if like {
		q = `INSERT INTO media_likes (media_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING`
	}
	tag, err := a.db.Exec(ctx, q, md.ID, me)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if like && tag.RowsAffected() > 0 {
		a.notify(ctx, "like", md.Uploader.ID, me, md.AlbumID, &md.ID, nil)
	} else if !like && tag.RowsAffected() > 0 {
		a.unnotifyLike(ctx, me, md.ID)
	}
	var out likeState
	if err := a.db.QueryRow(ctx, `SELECT count(*), coalesce(bool_or(user_id = $2), false) FROM media_likes WHERE media_id = $1`, md.ID, me).
		Scan(&out.LikeCount, &out.Liked); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, out)
}

// handleListLikes is who liked it, most recent first.
func (a *App) handleListLikes(w http.ResponseWriter, r *http.Request) {
	md, _, ok := a.visibleMedia(w, r)
	if !ok {
		return
	}
	rows, err := a.db.Query(r.Context(), `SELECT u.id, u.name, u.handle, u.avatar_url
		FROM media_likes l JOIN users u ON u.id = l.user_id WHERE l.media_id = $1 ORDER BY l.created_at DESC`, md.ID)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	defer rows.Close()
	out := []Person{}
	for rows.Next() {
		var p Person
		if err := rows.Scan(&p.ID, &p.Name, &p.Handle, &p.AvatarURL); err != nil {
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

const commentCols = `c.id, c.media_id, u.id, u.name, u.handle, u.avatar_url, c.body, c.created_at`

func scanComment(row interface{ Scan(...any) error }) (Comment, error) {
	var c Comment
	err := row.Scan(&c.ID, &c.MediaID, &c.Author.ID, &c.Author.Name, &c.Author.Handle, &c.Author.AvatarURL, &c.Body, &c.CreatedAt)
	return c, err
}

// handleListComments is a photo's comments, oldest first, like a conversation.
func (a *App) handleListComments(w http.ResponseWriter, r *http.Request) {
	md, _, ok := a.visibleMedia(w, r)
	if !ok {
		return
	}
	rows, err := a.db.Query(r.Context(), `SELECT `+commentCols+`
		FROM media_comments c JOIN users u ON u.id = c.author_id
		WHERE c.media_id = $1 ORDER BY c.created_at, c.id LIMIT $2`, md.ID, maxComments)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	defer rows.Close()
	out := []Comment{}
	for rows.Next() {
		c, err := scanComment(rows)
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		out = append(out, c)
	}
	if err := rows.Err(); err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, out)
}

func (a *App) handleAddComment(w http.ResponseWriter, r *http.Request) {
	md, _, ok := a.visibleMedia(w, r)
	if !ok {
		return
	}
	var in struct {
		Body string `json:"body"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	body := strings.TrimSpace(in.Body)
	if body == "" {
		writeError(w, 400, "Escreva alguma coisa.")
		return
	}
	if utf8.RuneCountInString(body) > maxCommentRunes {
		writeError(w, 400, "Comentários podem ter até 1000 caracteres.")
		return
	}
	ctx := r.Context()
	var id string
	if err := a.db.QueryRow(ctx, `INSERT INTO media_comments (media_id, author_id, body) VALUES ($1, $2, $3) RETURNING id`,
		md.ID, currentUser(ctx), body).Scan(&id); err != nil {
		a.serverError(w, r, err)
		return
	}
	c, err := scanComment(a.db.QueryRow(ctx, `SELECT `+commentCols+` FROM media_comments c JOIN users u ON u.id = c.author_id WHERE c.id = $1`, id))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	a.notify(ctx, "comment", md.Uploader.ID, currentUser(ctx), md.AlbumID, &md.ID, &id)
	writeJSON(w, 201, c)
}

// handleDeleteComment: the author, whoever sent the photo, or the album's owner.
func (a *App) handleDeleteComment(w http.ResponseWriter, r *http.Request) {
	id, ok := pathID(w, r, "id")
	if !ok {
		return
	}
	ctx := r.Context()
	me := currentUser(ctx)
	var mediaID, authorID, uploaderID, albumID string
	err := a.db.QueryRow(ctx, `SELECT c.media_id, c.author_id, m.uploader_id, m.album_id
		FROM media_comments c JOIN media m ON m.id = c.media_id WHERE c.id = $1`, id).Scan(&mediaID, &authorID, &uploaderID, &albumID)
	if isNoRows(err) {
		writeError(w, 404, "Comentário não encontrado.")
		return
	}
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	al, err := a.loadAlbum(ctx, albumID, me)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	if al == nil {
		writeError(w, 404, "Comentário não encontrado.")
		return
	}
	if authorID != me && uploaderID != me && al.Role != "owner" {
		writeError(w, 403, "Só quem escreveu, quem enviou a foto ou quem criou o álbum pode apagar.")
		return
	}
	if _, err := a.db.Exec(ctx, `DELETE FROM media_comments WHERE id = $1`, id); err != nil {
		a.serverError(w, r, err)
		return
	}
	w.WriteHeader(204)
}
