package main

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"

	"github.com/go-chi/chi/v5"
)

// Push notifications. The apps register their token (POST /api/me/devices). A loop picks up
// notifications not pushed yet (the same rows as the in-app list, so the text is the same and a batch
// of photos is one push) and sends them to every phone of the recipient. Without the APNs settings it
// doesn't run, and the apps keep the in-app list.
//
// Settings (secrets, never in the repo): APNS_KEY (the .p8 key's PEM text), APNS_KEY_ID, APNS_TEAM_ID.

// Pusher sends one notification to one phone.
type Pusher interface {
	Push(ctx context.Context, d Device, p PushMessage) error
}

type Device struct {
	Token, Platform, App string
	Sandbox              bool
}

type PushMessage struct {
	Body    string
	Badge   int
	AlbumID string
	MediaID string
}

// errGoneDevice: the phone no longer takes pushes for this app (uninstalled, or the token changed).
var errGoneDevice = errors.New("device gone")

// POST /api/me/devices {token, platform, app, sandbox}: this phone gets my pushes.
func (a *App) handleAddDevice(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Token    string `json:"token"`
		Platform string `json:"platform"`
		App      string `json:"app"`
		Sandbox  bool   `json:"sandbox"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	in.Token = strings.TrimSpace(in.Token)
	if len(in.Token) < 8 || len(in.Token) > 400 || (in.Platform != "ios" && in.Platform != "android") || len(in.App) < 3 || len(in.App) > 120 {
		writeError(w, 400, "Aparelho inválido.")
		return
	}
	// A token belongs to one person: signing in as someone else on the phone moves it.
	if _, err := a.db.Exec(r.Context(), `INSERT INTO device_tokens (token, user_id, platform, app, sandbox) VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (token) DO UPDATE SET user_id = $2, platform = $3, app = $4, sandbox = $5, updated_at = now()`,
		in.Token, currentUser(r.Context()), in.Platform, in.App, in.Sandbox); err != nil {
		a.serverError(w, r, err)
		return
	}
	w.WriteHeader(204)
}

// DELETE /api/me/devices/{token}: on sign-out, this phone stops getting my pushes.
func (a *App) handleRemoveDevice(w http.ResponseWriter, r *http.Request) {
	if _, err := a.db.Exec(r.Context(), `DELETE FROM device_tokens WHERE token = $1 AND user_id = $2`, chi.URLParam(r, "token"), currentUser(r.Context())); err != nil {
		a.serverError(w, r, err)
		return
	}
	w.WriteHeader(204)
}

// pushLoop sends what's new every few seconds until ctx ends.
func (a *App) pushLoop(ctx context.Context) {
	t := time.NewTicker(4 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			a.pushPending(ctx)
		}
	}
}

// pushPending claims the notifications not pushed yet (from the last hour: never a flood of old
// ones) and sends each to its recipient's phones. A claim is final: a failed send isn't retried.
func (a *App) pushPending(ctx context.Context) {
	rows, err := a.db.Query(ctx, `
		WITH claimed AS (
			UPDATE notifications SET pushed_at = now()
			WHERE id IN (SELECT id FROM notifications WHERE pushed_at IS NULL AND created_at > now() - interval '1 hour'
				ORDER BY created_at LIMIT 200 FOR UPDATE SKIP LOCKED)
			RETURNING id, user_id, kind, actor_id, album_id, media_id, comment_id, count)
		SELECT c.user_id, c.kind, u.name, al.id, al.title, coalesce(c.media_id::text, ''), coalesce(mc.body, ''), c.count
		FROM claimed c JOIN users u ON u.id = c.actor_id JOIN albums al ON al.id = c.album_id
		LEFT JOIN media_comments mc ON mc.id = c.comment_id`)
	if err != nil {
		a.log.Warn("push: claim", "err", err)
		return
	}
	type job struct {
		user string
		n    Notification
	}
	var jobs []job
	for rows.Next() {
		var j job
		var media string
		if err := rows.Scan(&j.user, &j.n.Kind, &j.n.Actor.Name, &j.n.AlbumID, &j.n.Album, &media, &j.n.comment, &j.n.Count); err != nil {
			rows.Close()
			a.log.Warn("push: scan", "err", err)
			return
		}
		if media != "" {
			j.n.MediaID = &media
		}
		j.n.write()
		jobs = append(jobs, j)
	}
	rows.Close()
	for _, j := range jobs {
		a.pushTo(ctx, j.user, j.n)
	}
}

func (a *App) pushTo(ctx context.Context, user string, n Notification) {
	rows, err := a.db.Query(ctx, `SELECT token, platform, app, sandbox FROM device_tokens WHERE user_id = $1`, user)
	if err != nil {
		a.log.Warn("push: devices", "err", err)
		return
	}
	var devices []Device
	for rows.Next() {
		var d Device
		if err := rows.Scan(&d.Token, &d.Platform, &d.App, &d.Sandbox); err == nil {
			devices = append(devices, d)
		}
	}
	rows.Close()
	if len(devices) == 0 {
		return
	}
	badge, _ := a.unreadCount(ctx, user)
	msg := PushMessage{Body: n.Text, Badge: badge, AlbumID: n.AlbumID}
	if n.MediaID != nil {
		msg.MediaID = *n.MediaID
	}
	for _, d := range devices {
		err := a.pusher.Push(ctx, d, msg)
		if errors.Is(err, errGoneDevice) {
			_, _ = a.db.Exec(ctx, `DELETE FROM device_tokens WHERE token = $1`, d.Token)
		} else if err != nil {
			a.log.Warn("push: send", "platform", d.Platform, "err", err)
		}
	}
}

// ── APNs ──

type apns struct {
	key       *ecdsa.PrivateKey
	keyID     string
	teamID    string
	http      *http.Client
	mu        sync.Mutex
	jwt       string
	jwtMadeAt time.Time
}

// newAPNs reads the settings; nil when they're missing (pushes off).
func newAPNs() (*apns, error) {
	keyPEM, keyID, teamID := os.Getenv("APNS_KEY"), os.Getenv("APNS_KEY_ID"), os.Getenv("APNS_TEAM_ID")
	if keyPEM == "" || keyID == "" || teamID == "" {
		return nil, nil
	}
	block, _ := pem.Decode([]byte(strings.ReplaceAll(keyPEM, `\n`, "\n")))
	if block == nil {
		return nil, errors.New("APNS_KEY isn't a PEM key")
	}
	k, err := x509.ParsePKCS8PrivateKey(block.Bytes)
	if err != nil {
		return nil, fmt.Errorf("APNS_KEY: %w", err)
	}
	ec, ok := k.(*ecdsa.PrivateKey)
	if !ok {
		return nil, errors.New("APNS_KEY isn't an EC key")
	}
	return &apns{key: ec, keyID: keyID, teamID: teamID, http: &http.Client{Timeout: 10 * time.Second}}, nil
}

// token is the provider JWT, kept for 50 minutes (Apple wants it at most hourly).
func (p *apns) token() (string, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.jwt != "" && time.Since(p.jwtMadeAt) < 50*time.Minute {
		return p.jwt, nil
	}
	enc := base64.RawURLEncoding
	head := enc.EncodeToString([]byte(`{"alg":"ES256","kid":"` + p.keyID + `"}`))
	now := time.Now()
	claims := enc.EncodeToString([]byte(fmt.Sprintf(`{"iss":"%s","iat":%d}`, p.teamID, now.Unix())))
	sum := sha256.Sum256([]byte(head + "." + claims))
	r, s, err := ecdsa.Sign(rand.Reader, p.key, sum[:])
	if err != nil {
		return "", err
	}
	sig := append(pad32(r), pad32(s)...)
	p.jwt = head + "." + claims + "." + enc.EncodeToString(sig)
	p.jwtMadeAt = now
	return p.jwt, nil
}

func pad32(n *big.Int) []byte {
	b := n.Bytes()
	out := make([]byte, 32)
	copy(out[32-len(b):], b)
	return out
}

func (p *apns) Push(ctx context.Context, d Device, m PushMessage) error {
	if d.Platform != "ios" {
		return nil // Android (FCM) comes with the Android app
	}
	jwt, err := p.token()
	if err != nil {
		return err
	}
	payload, _ := json.Marshal(map[string]any{
		"aps":      map[string]any{"alert": map[string]string{"title": "Albums", "body": m.Body}, "badge": m.Badge, "sound": "default", "thread-id": m.AlbumID},
		"album_id": m.AlbumID,
		"media_id": m.MediaID,
	})
	host := "https://api.push.apple.com"
	if d.Sandbox {
		host = "https://api.sandbox.push.apple.com"
	}
	req, err := http.NewRequestWithContext(ctx, "POST", host+"/3/device/"+d.Token, bytes.NewReader(payload))
	if err != nil {
		return err
	}
	req.Header.Set("authorization", "bearer "+jwt)
	req.Header.Set("apns-topic", d.App)
	req.Header.Set("apns-push-type", "alert")
	res, err := p.http.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode == 200 {
		return nil
	}
	body, _ := io.ReadAll(io.LimitReader(res.Body, 1024))
	if res.StatusCode == 410 || strings.Contains(string(body), "BadDeviceToken") || strings.Contains(string(body), "Unregistered") {
		return errGoneDevice
	}
	return fmt.Errorf("apns %d: %s", res.StatusCode, body)
}
