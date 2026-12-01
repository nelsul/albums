package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Finding places for the Roteiro, for free: OpenStreetMap through Photon (komoot's geocoder, made for
// search as you type), and Google Maps links read for their name and position. No Google API is
// called: following a share link is a plain redirect, and the page itself is never read.

type PlaceResult struct {
	Name   string  `json:"name"`
	Detail string  `json:"detail"` // address or area
	Lat    float64 `json:"lat"`
	Lng    float64 `json:"lng"`
	Hours  string  `json:"hours,omitempty"`
	Link   string  `json:"link,omitempty"`
}

// PlaceFinder is the outside world for places; tests use a fake.
type PlaceFinder interface {
	Search(ctx context.Context, q string, lat, lng float64) ([]PlaceResult, error)
	// Reverse names the address at a position ("" when unknown).
	Reverse(ctx context.Context, lat, lng float64) (string, error)
	// Follow returns where a Google Maps share link leads.
	Follow(ctx context.Context, link string) (string, error)
}

// googleHosts are the only hosts a link may start at or redirect through.
var googleHosts = map[string]bool{
	"maps.app.goo.gl": true, "goo.gl": true, "g.co": true,
	"maps.google.com": true, "www.google.com": true, "google.com": true,
	"maps.google.com.br": true, "www.google.com.br": true, "google.com.br": true,
}

func isGoogleMapsURL(raw string) bool {
	u, err := url.Parse(raw)
	return err == nil && u.Scheme == "https" && googleHosts[strings.ToLower(u.Hostname())] && u.Port() == ""
}

type photon struct {
	http *http.Client
	mu   sync.Mutex
	hits map[string]photonHit
}

type photonHit struct {
	at  time.Time
	out []PlaceResult
}

func newPhoton() *photon {
	return &photon{
		http: &http.Client{
			Timeout: 6 * time.Second,
			// Share links redirect a few times; every hop must stay on Google's hosts.
			CheckRedirect: func(req *http.Request, via []*http.Request) error {
				if len(via) >= 5 {
					return errors.New("too many redirects")
				}
				if !isGoogleMapsURL(req.URL.String()) {
					return http.ErrUseLastResponse
				}
				return nil
			},
		},
		hits: map[string]photonHit{},
	}
}

const userAgent = "albums/1.0 (+https://github.com/nelsul/albums)"

type photonFeature struct {
	Geometry struct {
		Coordinates [2]float64 `json:"coordinates"`
	} `json:"geometry"`
	Properties map[string]any `json:"properties"`
}

func (p *photon) get(ctx context.Context, u string) ([]photonFeature, error) {
	req, err := http.NewRequestWithContext(ctx, "GET", u, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", userAgent)
	res, err := p.http.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return nil, fmt.Errorf("photon %d", res.StatusCode)
	}
	var body struct {
		Features []photonFeature `json:"features"`
	}
	if err := json.NewDecoder(io.LimitReader(res.Body, 2<<20)).Decode(&body); err != nil {
		return nil, err
	}
	return body.Features, nil
}

func prop(f photonFeature, k string) string {
	s, _ := f.Properties[k].(string)
	return s
}

// detail is the address part of a result: street and number, district, city, state, without repeats.
func detail(f photonFeature) string {
	street := prop(f, "street")
	if n := prop(f, "housenumber"); street != "" && n != "" {
		street += ", " + n
	}
	var parts []string
	for _, s := range []string{street, prop(f, "district"), prop(f, "city"), prop(f, "state")} {
		if s == "" || s == prop(f, "name") {
			continue
		}
		dup := false
		for _, p := range parts {
			dup = dup || p == s
		}
		if !dup {
			parts = append(parts, s)
		}
	}
	return strings.Join(parts, " · ")
}

func (p *photon) cached(key string) ([]PlaceResult, bool) {
	p.mu.Lock()
	defer p.mu.Unlock()
	h, ok := p.hits[key]
	if ok && time.Since(h.at) < 24*time.Hour {
		return h.out, true
	}
	return nil, false
}

func (p *photon) keep(key string, out []PlaceResult) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if len(p.hits) > 1000 {
		p.hits = map[string]photonHit{}
	}
	p.hits[key] = photonHit{at: time.Now(), out: out}
}

func (p *photon) Search(ctx context.Context, q string, lat, lng float64) ([]PlaceResult, error) {
	// The bias point is rounded so nearby searches share the cache (about 10 km).
	key := fmt.Sprintf("s|%s|%.1f|%.1f", strings.ToLower(q), lat, lng)
	if out, ok := p.cached(key); ok {
		return out, nil
	}
	v := url.Values{"q": {q}, "limit": {"8"}, "lat": {fmt.Sprintf("%.1f", lat)}, "lon": {fmt.Sprintf("%.1f", lng)}}
	fs, err := p.get(ctx, "https://photon.komoot.io/api/?"+v.Encode())
	if err != nil {
		return nil, err
	}
	out := []PlaceResult{}
	for _, f := range fs {
		if prop(f, "name") == "" {
			continue
		}
		// OpenStreetMap often has the same place twice (an area and its point, a building and its shop).
		lat, lng := f.Geometry.Coordinates[1], f.Geometry.Coordinates[0]
		dup := false
		for _, o := range out {
			dup = dup || (strings.EqualFold(o.Name, prop(f, "name")) && distanceM(o.Lat, o.Lng, lat, lng) < 3000)
		}
		if dup {
			continue
		}
		r := PlaceResult{Name: prop(f, "name"), Detail: detail(f), Lng: f.Geometry.Coordinates[0], Lat: f.Geometry.Coordinates[1]}
		if h, ok := f.Properties["opening_hours"].(string); ok {
			r.Hours = h
		}
		out = append(out, r)
	}
	p.keep(key, out)
	return out, nil
}

func (p *photon) Reverse(ctx context.Context, lat, lng float64) (string, error) {
	key := fmt.Sprintf("r|%.4f|%.4f", lat, lng)
	if out, ok := p.cached(key); ok && len(out) > 0 {
		return out[0].Detail, nil
	}
	v := url.Values{"lat": {strconv.FormatFloat(lat, 'f', 6, 64)}, "lon": {strconv.FormatFloat(lng, 'f', 6, 64)}, "limit": {"1"}}
	fs, err := p.get(ctx, "https://photon.komoot.io/reverse?"+v.Encode())
	if err != nil || len(fs) == 0 {
		return "", err
	}
	d := detail(fs[0])
	if d == "" {
		d = prop(fs[0], "name")
	}
	p.keep(key, []PlaceResult{{Detail: d}})
	return d, nil
}

func (p *photon) Follow(ctx context.Context, link string) (string, error) {
	req, err := http.NewRequestWithContext(ctx, "GET", link, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", userAgent)
	res, err := p.http.Do(req)
	if err != nil {
		return "", err
	}
	res.Body.Close()
	// A redirect that left Google's hosts stops there (ErrUseLastResponse): use the last good URL.
	if loc := res.Header.Get("Location"); loc != "" && res.StatusCode >= 300 && res.StatusCode < 400 {
		if next, err := res.Request.URL.Parse(loc); err == nil && isGoogleMapsURL(next.String()) {
			return next.String(), nil
		}
	}
	return res.Request.URL.String(), nil
}

var (
	reBang    = regexp.MustCompile(`!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)`)
	reAt      = regexp.MustCompile(`@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)`)
	reLatLng  = regexp.MustCompile(`^\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*$`)
	rePlaceIn = regexp.MustCompile(`/maps/place/([^/]+)`)
)

// parseMapsURL reads the name and position out of a full Google Maps URL. The place's own position
// (!3d…!4d…) wins over the map's center (@lat,lng); ?q= or ?query= may hold either.
func parseMapsURL(raw string) (name string, lat, lng float64, ok bool) {
	u, err := url.Parse(raw)
	if err != nil {
		return "", 0, 0, false
	}
	if m := rePlaceIn.FindStringSubmatch(u.EscapedPath()); m != nil {
		if n, err := url.PathUnescape(strings.ReplaceAll(m[1], "+", " ")); err == nil {
			name = strings.TrimSpace(n)
		}
	}
	whole := u.EscapedPath() + "?" + u.RawQuery
	set := func(a, b string) bool {
		la, e1 := strconv.ParseFloat(a, 64)
		ln, e2 := strconv.ParseFloat(b, 64)
		if e1 != nil || e2 != nil || !validCoords(la, ln) || (la == 0 && ln == 0) {
			return false
		}
		lat, lng, ok = la, ln, true
		return true
	}
	if m := reBang.FindAllStringSubmatch(whole, -1); len(m) > 0 && set(m[len(m)-1][1], m[len(m)-1][2]) {
		return
	}
	q := u.Query()
	for _, k := range []string{"q", "query", "ll", "destination"} {
		v := q.Get(k)
		if v == "" {
			continue
		}
		if m := reLatLng.FindStringSubmatch(v); m != nil && set(m[1], m[2]) {
			return
		}
		if name == "" && k != "ll" {
			name = strings.TrimSpace(v)
		}
	}
	if m := reAt.FindStringSubmatch(u.EscapedPath()); m != nil {
		set(m[1], m[2])
	}
	return
}

// GET /api/places?q=&lat=&lng=: OpenStreetMap places, ranked near lat/lng (the trip's map).
func (a *App) handleSearchPlaces(w http.ResponseWriter, r *http.Request) {
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	if n := len([]rune(q)); n < 2 || n > 100 {
		writeError(w, 400, "Digite de 2 a 100 letras.")
		return
	}
	lat, _ := strconv.ParseFloat(r.URL.Query().Get("lat"), 64)
	lng, _ := strconv.ParseFloat(r.URL.Query().Get("lng"), 64)
	if !validCoords(lat, lng) || (lat == 0 && lng == 0) {
		lat, lng = -15.78, -47.93 // Brazil's middle
	}
	out, err := a.places.Search(r.Context(), q, lat, lng)
	if err != nil {
		a.log.Warn("place search failed", "err", err)
		writeError(w, 502, "A busca de lugares não respondeu. Tente de novo.")
		return
	}
	writeJSON(w, 200, out)
}

// POST /api/places/from-link {"url"}: a Google Maps link (pasted or shared) → its name and position.
func (a *App) handlePlaceFromLink(w http.ResponseWriter, r *http.Request) {
	var in struct {
		URL string `json:"url"`
	}
	if !decodeJSON(w, r, &in) {
		return
	}
	link := extractURL(in.URL)
	if link == "" || !isGoogleMapsURL(link) {
		writeError(w, 400, "Cole um link do Google Maps.")
		return
	}
	ctx := r.Context()
	full := link
	if _, _, _, ok := parseMapsURL(link); !ok {
		f, err := a.places.Follow(ctx, link)
		if err != nil {
			a.log.Warn("maps link failed", "err", err)
			writeError(w, 502, "O Google Maps não respondeu. Tente de novo.")
			return
		}
		full = f
	}
	name, lat, lng, ok := parseMapsURL(full)
	if !ok && name != "" {
		// Some links carry only the place's name: look it up.
		if found, err := a.places.Search(ctx, name, -15.78, -47.93); err == nil && len(found) > 0 {
			found[0].Link = link
			writeJSON(w, 200, found[0])
			return
		}
	}
	if !ok {
		writeError(w, 422, "Não deu para ler o lugar desse link. Busque pelo nome ou marque no mapa.")
		return
	}
	if name == "" {
		name = "Lugar do Google Maps"
	}
	addr, _ := a.places.Reverse(ctx, lat, lng)
	writeJSON(w, 200, PlaceResult{Name: name, Detail: addr, Lat: lat, Lng: lng, Link: link})
}

// extractURL takes the link out of shared text ("Mercado Público\nhttps://maps.app.goo.gl/…").
func extractURL(s string) string {
	for _, f := range strings.Fields(s) {
		if strings.HasPrefix(f, "https://") {
			return f
		}
	}
	return ""
}
