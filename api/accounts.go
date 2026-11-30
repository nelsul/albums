package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"time"
)

// People log in, edit their profile and make friends at the account service
// (accounts.nelsul.com, github.com/nelsul/accounts), shared by every nelsul.com app. The apps
// talk to it directly for that; this server only asks it, on the internal Docker network,
// whose session a token is.
//
// Albums keeps a local users row per account (users.account_id) for its own tables, with a
// copy of the name, @ and photo, refreshed whenever the account changes.

// sessionCookie is the account service's cookie, set on the parent domain.
const sessionCookie = "nelsul_session"

// Account is a person as the account service describes them.
type Account struct {
	ID        string    `json:"id"`
	Email     string    `json:"email"`
	Name      string    `json:"name"`
	Handle    string    `json:"handle"`
	AvatarURL string    `json:"avatar_url"`
	UpdatedAt time.Time `json:"updated_at"`
}

// Accounts is what Albums asks the account service. Tests use a fake.
type Accounts interface {
	// Session returns the account behind a session token, or nil when there is none.
	Session(ctx context.Context, token string) (*Account, error)
	// Forget drops what is cached for a session, after a logout or a profile change.
	Forget(token string)
	// ByEmail finds the accounts with these emails (for importing people known by email).
	// Emails without an account are left out.
	ByEmail(ctx context.Context, emails []string) ([]Account, error)
}

// accountsClient calls the internal API of the account service.
type accountsClient struct {
	base, token string
	http        *http.Client

	mu       sync.Mutex
	sessions map[string]cachedSession
}

type cachedSession struct {
	account *Account
	until   time.Time
}

// sessionCacheTTL is how long a session is trusted without asking again. A logout takes at
// most this long to reach Albums, unless the app calls /api/session/forget first.
const sessionCacheTTL = time.Minute

func newAccountsClient(base, token string) *accountsClient {
	return &accountsClient{base: strings.TrimRight(base, "/"), token: token, http: &http.Client{Timeout: 5 * time.Second}, sessions: map[string]cachedSession{}}
}

func (c *accountsClient) get(ctx context.Context, path string, header http.Header, out any) (int, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.base+path, nil)
	if err != nil {
		return 0, err
	}
	for k, v := range header {
		req.Header[k] = v
	}
	req.Header.Set("Authorization", "Bearer "+c.token)
	res, err := c.http.Do(req)
	if err != nil {
		return 0, fmt.Errorf("accounts %s: %w", path, err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return res.StatusCode, nil
	}
	return res.StatusCode, json.NewDecoder(res.Body).Decode(out)
}

func (c *accountsClient) Session(ctx context.Context, token string) (*Account, error) {
	if token == "" {
		return nil, nil
	}
	key := hashToken(token)
	c.mu.Lock()
	cached, ok := c.sessions[key]
	c.mu.Unlock()
	if ok && time.Now().Before(cached.until) {
		return cached.account, nil
	}
	var acc Account
	status, err := c.get(ctx, "/internal/session", http.Header{"X-Session-Token": {token}}, &acc)
	if err != nil {
		return nil, err
	}
	var out *Account
	switch status {
	case http.StatusOK:
		out = &acc
	case http.StatusUnauthorized:
	default:
		return nil, fmt.Errorf("accounts session: status %d", status)
	}
	c.mu.Lock()
	if len(c.sessions) > 10000 {
		c.sessions = map[string]cachedSession{}
	}
	c.sessions[key] = cachedSession{account: out, until: time.Now().Add(sessionCacheTTL)}
	c.mu.Unlock()
	return out, nil
}

func (c *accountsClient) ByEmail(ctx context.Context, emails []string) ([]Account, error) {
	body, err := json.Marshal(map[string]any{"emails": emails})
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.base+"/internal/accounts/lookup", bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "Bearer "+c.token)
	req.Header.Set("Content-Type", "application/json")
	res, err := c.http.Do(req)
	if err != nil {
		return nil, fmt.Errorf("accounts lookup: %w", err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("accounts lookup: status %d", res.StatusCode)
	}
	var out []Account
	return out, json.NewDecoder(res.Body).Decode(&out)
}

func (c *accountsClient) Forget(token string) {
	c.mu.Lock()
	delete(c.sessions, hashToken(token))
	c.mu.Unlock()
}

// linked remembers which account version each local row already copies, so most requests
// don't write anything.
type linked struct {
	mu   sync.Mutex
	seen map[string]time.Time // account id → updated_at copied
}

// linkUser returns the local user of an account, creating or refreshing the row when needed.
func (a *App) linkUser(ctx context.Context, acc Account) (string, error) {
	if acc.ID == "" || acc.Email == "" {
		return "", fmt.Errorf("account %q without an email: can't link it", acc.ID)
	}
	a.links.mu.Lock()
	seen, ok := a.links.seen[acc.ID]
	a.links.mu.Unlock()
	var id string
	if ok && seen.Equal(acc.UpdatedAt) {
		err := a.db.QueryRow(ctx, `SELECT id FROM users WHERE account_id = $1`, acc.ID).Scan(&id)
		if err == nil {
			return id, nil
		} else if !isNoRows(err) {
			return "", err
		}
	}
	err := a.db.QueryRow(ctx, `
		INSERT INTO users (account_id, email, name, handle, avatar_url) VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (account_id) DO UPDATE SET
			email = excluded.email, name = excluded.name, handle = excluded.handle,
			avatar_url = excluded.avatar_url, updated_at = now()
		WHERE (users.email, users.name, users.handle, users.avatar_url)
			IS DISTINCT FROM (excluded.email, excluded.name, excluded.handle, excluded.avatar_url)
		RETURNING id`, acc.ID, acc.Email, acc.Name, acc.Handle, acc.AvatarURL).Scan(&id)
	if isNoRows(err) {
		// Nothing changed, so the upsert returned no row.
		err = a.db.QueryRow(ctx, `SELECT id FROM users WHERE account_id = $1`, acc.ID).Scan(&id)
	}
	if err != nil {
		return "", err
	}
	a.links.mu.Lock()
	if a.links.seen == nil || len(a.links.seen) > 10000 {
		a.links.seen = map[string]time.Time{}
	}
	a.links.seen[acc.ID] = acc.UpdatedAt
	a.links.mu.Unlock()
	return id, nil
}

// requireUser finds the person behind the session and their local user.
func (a *App) requireUser(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		token := sessionToken(r)
		if token == "" {
			writeError(w, 401, "Entre para continuar.")
			return
		}
		acc, err := a.accounts.Session(r.Context(), token)
		if err != nil {
			a.log.Error("accounts session", "err", err)
			writeError(w, 503, "Não deu para conferir o seu login agora. Tente de novo.")
			return
		} else if acc == nil {
			writeError(w, 401, "Entre para continuar.")
			return
		}
		userID, err := a.linkUser(r.Context(), *acc)
		if err != nil {
			a.serverError(w, r, err)
			return
		}
		ctx := context.WithValue(r.Context(), userKey, userID)
		ctx = context.WithValue(ctx, accountKey, acc.ID)
		ctx = context.WithValue(ctx, tokenKey, token)
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}

// Person is someone as the apps show them.
type Person struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Handle    string `json:"handle"`
	AvatarURL string `json:"avatar_url"`
}

func (a *App) loadPerson(ctx context.Context, id string) (Person, error) {
	p := Person{ID: id}
	err := a.db.QueryRow(ctx, `SELECT name, handle, avatar_url FROM users WHERE id = $1`, id).Scan(&p.Name, &p.Handle, &p.AvatarURL)
	return p, err
}

func (a *App) handleMe(w http.ResponseWriter, r *http.Request) {
	p, err := a.loadPerson(r.Context(), currentUser(r.Context()))
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, p)
}

// handleSyncMe copies the account again right away. The apps call it after changing the
// profile at the account service, so Albums shows the new name or photo at once.
func (a *App) handleSyncMe(w http.ResponseWriter, r *http.Request) {
	token, _ := r.Context().Value(tokenKey).(string)
	a.accounts.Forget(token)
	acc, err := a.accounts.Session(r.Context(), token)
	if err != nil {
		a.serverError(w, r, err)
		return
	} else if acc == nil {
		writeError(w, 401, "Entre para continuar.")
		return
	}
	id, err := a.linkUser(r.Context(), *acc)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	p, err := a.loadPerson(r.Context(), id)
	if err != nil {
		a.serverError(w, r, err)
		return
	}
	writeJSON(w, 200, p)
}

// handleForgetSession drops the cached session before the app logs out at the account
// service, so Albums doesn't keep the person logged in for the cache's minute.
func (a *App) handleForgetSession(w http.ResponseWriter, r *http.Request) {
	if token := sessionToken(r); token != "" {
		a.accounts.Forget(token)
	}
	writeJSON(w, 200, map[string]bool{"ok": true})
}
