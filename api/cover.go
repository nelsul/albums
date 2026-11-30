package main

import (
	"fmt"
	"io"
	"net/http"
	"strings"
)

// The album's cover. Only the owner chooses it:
//   - PUT /api/albums/{id}/cover {"media_id"}: one of the album's photos or videos (its display
//     version, or the poster for a video);
//   - PUT /api/albums/{id}/cover with a JPEG or WebP body: a photo of its own (the app sends it
//     already framed and resized, up to 4 MB);
//   - DELETE /api/albums/{id}/cover: back to automatic (the newest photo).

const maxCoverBytes = 4 << 20

func (a *App) handleSetCover(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	ctx := r.Context()
	ctype := strings.ToLower(strings.TrimSpace(strings.Split(r.Header.Get("Content-Type"), ";")[0]))
	oldKey := al.coverKey

	if ctype == "application/json" {
		var in struct {
			MediaID string `json:"media_id"`
		}
		if !decodeJSON(w, r, &in) {
			return
		}
		var ok bool
		if err := a.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM media WHERE id = $1 AND album_id = $2 AND (status = 'ready' OR preview_key <> ''))`,
			in.MediaID, al.ID).Scan(&ok); err != nil || !ok {
			writeError(w, 400, "Essa foto não está neste álbum.")
			return
		}
		if _, err := a.db.Exec(ctx, `UPDATE albums SET cover_media_id = $2, cover_key = '', updated_at = now() WHERE id = $1`, al.ID, in.MediaID); err != nil {
			a.serverError(w, r, err)
			return
		}
	} else {
		ext := map[string]string{"image/jpeg": "jpg", "image/webp": "webp"}[ctype]
		if ext == "" {
			writeError(w, 400, "A capa deve ser JPEG ou WEBP.")
			return
		}
		data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxCoverBytes+1))
		if err != nil || len(data) == 0 || len(data) > maxCoverBytes {
			writeError(w, 400, "A capa pode ter até 4 MB.")
			return
		}
		var token string
		if err := a.db.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&token); err != nil {
			a.serverError(w, r, err)
			return
		}
		key := fmt.Sprintf("covers/%s/%s.%s", al.ID, token, ext)
		if err := a.store.PutBytes(ctx, key, data, ctype); err != nil {
			a.serverError(w, r, err)
			return
		}
		if _, err := a.db.Exec(ctx, `UPDATE albums SET cover_key = $2, cover_media_id = NULL, updated_at = now() WHERE id = $1`, al.ID, key); err != nil {
			a.serverError(w, r, err)
			return
		}
	}
	a.dropOldCover(r, oldKey)
	a.writeAlbum(w, r, al.ID)
}

func (a *App) handleClearCover(w http.ResponseWriter, r *http.Request) {
	al, ok := a.ownerAlbum(w, r)
	if !ok {
		return
	}
	if _, err := a.db.Exec(r.Context(), `UPDATE albums SET cover_key = '', cover_media_id = NULL, updated_at = now() WHERE id = $1`, al.ID); err != nil {
		a.serverError(w, r, err)
		return
	}
	a.dropOldCover(r, al.coverKey)
	a.writeAlbum(w, r, al.ID)
}

// dropOldCover deletes a replaced photo of its own from the bucket (best effort).
func (a *App) dropOldCover(r *http.Request, key string) {
	if key == "" {
		return
	}
	if err := a.store.Remove(r.Context(), []string{key}); err != nil {
		a.log.Warn("remove old cover", "key", key, "err", err)
	}
}

func (a *App) writeAlbum(w http.ResponseWriter, r *http.Request, id string) {
	al, err := a.loadAlbum(r.Context(), id, currentUser(r.Context()))
	if err != nil || al == nil {
		a.serverError(w, r, fmt.Errorf("reload album %s: %v", id, err))
		return
	}
	writeJSON(w, 200, al)
}
