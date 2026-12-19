package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// The media worker makes the optimized versions of each photo and video once its original is in the
// bucket, as Apple Photos does: a tiny placeholder that shows at once, a square thumbnail for the
// grid, a version sized for the screen, and for videos a poster and a light 720p MP4. The original is
// never changed. It runs inside the API process, one file at a time (the server has 2 vCPUs), and
// claims work from Postgres with a lease, so a restart in the middle just retries.

// Derived is what the processor made, as files in its work folder.
type Derived struct {
	Thumb       string // square, 480 px, WebP
	Display     string // longest side 1600 px, WebP (photos)
	Poster      string // a frame, longest side 1280 px, WebP (videos)
	Video       string // H.264 720p MP4 (videos)
	Placeholder string // a data: URI of a ~24 px JPEG
	Width       int
	Height      int
	Duration    float64    // seconds (videos)
	TakenAt     *time.Time // when it was taken, read from the file (used only when the app didn't send it)
	Lat, Lng    *float64   // where it was taken, from the file's GPS (kept only when there's no location yet)
}

// Processor turns an original into its derived files. Tests use a fake.
type Processor interface {
	Photo(ctx context.Context, src, dir string) (Derived, error)
	Video(ctx context.Context, src, dir string) (Derived, error)
}

// toolProcessor runs libvips and ffmpeg (installed in the Docker image).
type toolProcessor struct{}

// mediaToolsAvailable says whether this machine has the tools the processor needs.
func mediaToolsAvailable() bool {
	for _, t := range []string{"vipsthumbnail", "vipsheader", "ffmpeg", "ffprobe"} {
		if _, err := exec.LookPath(t); err != nil {
			return false
		}
	}
	return true
}

func execTool(ctx context.Context, name string, args ...string) ([]byte, error) {
	cmd := exec.CommandContext(ctx, name, args...)
	var out, errb bytes.Buffer
	cmd.Stdout, cmd.Stderr = &out, &errb
	if err := cmd.Run(); err != nil {
		msg := strings.TrimSpace(errb.String())
		if len(msg) > 300 {
			msg = msg[:300]
		}
		return nil, fmt.Errorf("%s: %w: %s", name, err, msg)
	}
	return out.Bytes(), nil
}

// thumb resizes with vipsthumbnail, which also applies the EXIF rotation and drops the metadata.
func thumb(ctx context.Context, in, out, size, opts string, crop bool) error {
	args := []string{in, "--size", size, "-o", out + "[" + opts + "]"}
	if crop {
		args = append(args, "--smartcrop", "attention")
	}
	_, err := execTool(ctx, "vipsthumbnail", args...)
	return err
}

func vipsSize(ctx context.Context, file string) (int, int, error) {
	w, err := execTool(ctx, "vipsheader", "-f", "width", file)
	if err != nil {
		return 0, 0, err
	}
	h, err := execTool(ctx, "vipsheader", "-f", "height", file)
	if err != nil {
		return 0, 0, err
	}
	wi, _ := strconv.Atoi(strings.TrimSpace(string(w)))
	hi, _ := strconv.Atoi(strings.TrimSpace(string(h)))
	return wi, hi, nil
}

// placeholder is a ~24 px JPEG of the picture as a data: URI (well under 1 KB), for the apps to blur.
func placeholder(ctx context.Context, in, dir string) (string, error) {
	out := filepath.Join(dir, "placeholder.jpg")
	if err := thumb(ctx, in, out, "24x24", "Q=45,strip", false); err != nil {
		return "", err
	}
	b, err := os.ReadFile(out)
	if err != nil {
		return "", err
	}
	return "data:image/jpeg;base64," + base64.StdEncoding.EncodeToString(b), nil
}

// decodable returns a file libvips can read: the original, or a PNG ffmpeg decoded when libvips
// doesn't know the format (some HEIC variants).
func decodable(ctx context.Context, src, dir string) (string, error) {
	if _, err := execTool(ctx, "vipsheader", src); err == nil {
		return src, nil
	}
	png := filepath.Join(dir, "decoded.png")
	if _, err := execTool(ctx, "ffmpeg", "-v", "error", "-y", "-i", src, "-frames:v", "1", "-update", "1", png); err != nil {
		return "", err
	}
	return png, nil
}

func (toolProcessor) Photo(ctx context.Context, src, dir string) (Derived, error) {
	img, err := decodable(ctx, src, dir)
	if err != nil {
		return Derived{}, err
	}
	d := Derived{Display: filepath.Join(dir, "display.webp"), Thumb: filepath.Join(dir, "thumb.webp")}
	if err := thumb(ctx, img, d.Display, "1600x1600>", "Q=82,strip", false); err != nil {
		return Derived{}, err
	}
	if err := thumb(ctx, img, d.Thumb, "480x480", "Q=78,strip", true); err != nil {
		return Derived{}, err
	}
	if d.Width, d.Height, err = vipsSize(ctx, d.Display); err != nil {
		return Derived{}, err
	}
	d.Placeholder, err = placeholder(ctx, d.Display, dir)
	d.TakenAt = exifTaken(ctx, src)
	d.Lat, d.Lng = fileGPS(ctx, src)
	return d, err
}

// fileGPS is where a photo or video was taken, read with exiftool: GPSLatitude/GPSLongitude in
// photos, GPSCoordinates ("lat lng alt") in iPhone and Android videos. nil when there's none.
func fileGPS(ctx context.Context, file string) (lat, lng *float64) {
	out, err := execTool(ctx, "exiftool", "-n", "-j", "-GPSLatitude", "-GPSLongitude", "-GPSCoordinates", file)
	if err != nil {
		return nil, nil
	}
	return parseGPS(out)
}

func parseGPS(exiftoolJSON []byte) (lat, lng *float64) {
	var tags []map[string]any
	if json.Unmarshal(exiftoolJSON, &tags) != nil || len(tags) == 0 {
		return nil, nil
	}
	num := func(v any) (float64, bool) {
		switch x := v.(type) {
		case float64:
			return x, true
		case string:
			f, err := strconv.ParseFloat(strings.TrimSpace(x), 64)
			return f, err == nil
		}
		return 0, false
	}
	la, okA := num(tags[0]["GPSLatitude"])
	lo, okB := num(tags[0]["GPSLongitude"])
	if !okA || !okB {
		if c, ok := tags[0]["GPSCoordinates"].(string); ok {
			f := strings.FieldsFunc(c, func(r rune) bool { return r == ' ' || r == ',' })
			if len(f) >= 2 {
				la, okA = num(f[0])
				lo, okB = num(f[1])
			}
		}
	}
	// 0,0 is what some phones write when they had no fix.
	if !okA || !okB || la < -90 || la > 90 || lo < -180 || lo > 180 || (la == 0 && lo == 0) {
		return nil, nil
	}
	return &la, &lo
}

// exifTaken is the photo's capture time from EXIF. The camera writes its local clock, with the offset
// in a separate tag on newer phones; without it, the server's time zone (TZ, Brazil) is the best guess.
func exifTaken(ctx context.Context, file string) *time.Time {
	field := func(name string) string {
		out, err := execTool(ctx, "vipsheader", "-f", name, file)
		if err != nil {
			return ""
		}
		v := strings.TrimSpace(string(out))
		if i := strings.Index(v, " ("); i > 0 {
			v = v[:i] // "2026:11:14 15:43:51 (2026:11:14 15:43:51, ASCII, …)"
		}
		return v
	}
	if t := parseExifTime(field("exif-ifd2-DateTimeOriginal"), field("exif-ifd2-OffsetTimeOriginal")); t != nil {
		return t
	}
	// A scan or an export may only say when it was made into a file.
	return parseExifTime(field("exif-ifd2-DateTimeDigitized"), field("exif-ifd2-OffsetTimeDigitized"))
}

func parseExifTime(local, offset string) *time.Time {
	if local == "" || strings.HasPrefix(local, "0000") {
		return nil
	}
	loc := time.Local
	if offset != "" {
		if o, err := time.Parse("-07:00", offset); err == nil {
			loc = o.Location()
		}
	}
	t, err := time.ParseInLocation("2006:01:02 15:04:05", local, loc)
	if err != nil || t.Year() < 2000 {
		return nil
	}
	return &t
}

type probeInfo struct {
	Streams []struct {
		CodecType     string `json:"codec_type"`
		Width         int    `json:"width"`
		Height        int    `json:"height"`
		ColorTransfer string `json:"color_transfer"`
	} `json:"streams"`
	Format struct {
		Duration string            `json:"duration"`
		Tags     map[string]string `json:"tags"`
	} `json:"format"`
}

// taken is a video's capture time: the iPhone's creationdate (with its offset), else creation_time (UTC).
func (p probeInfo) taken() *time.Time {
	for _, k := range []string{"com.apple.quicktime.creationdate", "creation_time"} {
		if v := p.Format.Tags[k]; v != "" {
			if t, err := time.Parse(time.RFC3339Nano, v); err == nil && t.Year() >= 2000 {
				return &t
			}
			if t, err := time.Parse("2006-01-02T15:04:05-0700", v); err == nil && t.Year() >= 2000 {
				return &t
			}
		}
	}
	return nil
}

func probe(ctx context.Context, file string) (probeInfo, error) {
	var p probeInfo
	out, err := execTool(ctx, "ffprobe", "-v", "error", "-print_format", "json", "-show_streams", "-show_format", file)
	if err != nil {
		return p, err
	}
	return p, json.Unmarshal(out, &p)
}

func (p probeInfo) video() (w, h int, transfer string, ok bool) {
	for _, s := range p.Streams {
		if s.CodecType == "video" {
			return s.Width, s.Height, s.ColorTransfer, true
		}
	}
	return 0, 0, "", false
}

func (toolProcessor) Video(ctx context.Context, src, dir string) (Derived, error) {
	info, err := probe(ctx, src)
	if err != nil {
		return Derived{}, err
	}
	_, _, transfer, ok := info.video()
	if !ok {
		return Derived{}, errors.New("no video stream")
	}
	taken := info.taken()
	// iPhone HDR (HLG / PQ) is tone-mapped to SDR, or it looks washed out on most phones.
	hdr := transfer == "arib-std-b67" || transfer == "smpte2084"
	scale := "scale='if(gt(iw,ih),min(1280,iw),-2)':'if(gt(iw,ih),-2,min(1280,ih))'"
	tonemap := "zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv"
	// Shrink first, then tone-map: tone mapping works in 32-bit float, so doing it on the 720p frame
	// instead of the 4K one takes ~9x less memory (a 4K HDR clip was killed in a 2.8 GB container).
	vf := scale + ",format=yuv420p"
	if hdr {
		vf = scale + "," + tonemap + ",format=yuv420p"
	}
	d := Derived{Video: filepath.Join(dir, "video.mp4"), Poster: filepath.Join(dir, "poster.webp"), Thumb: filepath.Join(dir, "thumb.webp")}
	// 720p, at most 30 fps and ~2.5 Mbps: light enough to stream on mobile data on a Lite phone.
	// "-threads 2" before "-i" limits the decoder too: by default it runs one thread per core, each
	// holding 4K frames, which got iPhone 4K/60 HDR clips killed for memory.
	if _, err := execTool(ctx, "nice", "-n", "10", "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-threads", "2", "-i", src,
		"-map", "0:v:0", "-map", "0:a:0?", "-vf", vf, "-fpsmax", "30",
		"-c:v", "libx264", "-preset", "veryfast", "-crf", "24", "-maxrate", "2500k", "-bufsize", "5M", "-profile:v", "high",
		"-c:a", "aac", "-b:a", "128k", "-ac", "2", "-movflags", "+faststart", "-threads", "2", d.Video); err != nil {
		return Derived{}, err
	}
	out, err := probe(ctx, d.Video)
	if err != nil {
		return Derived{}, err
	}
	d.Width, d.Height, _, _ = out.video()
	d.Duration, _ = strconv.ParseFloat(out.Format.Duration, 64)
	frame := filepath.Join(dir, "frame.jpg")
	at := strconv.FormatFloat(min(1, d.Duration/2), 'f', 2, 64)
	if _, err := execTool(ctx, "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-ss", at, "-i", d.Video, "-frames:v", "1", "-q:v", "3", frame); err != nil {
		return Derived{}, err
	}
	if err := thumb(ctx, frame, d.Poster, "1280x1280>", "Q=80,strip", false); err != nil {
		return Derived{}, err
	}
	if err := thumb(ctx, frame, d.Thumb, "480x480", "Q=78,strip", true); err != nil {
		return Derived{}, err
	}
	d.Placeholder, err = placeholder(ctx, frame, dir)
	d.TakenAt = taken
	d.Lat, d.Lng = fileGPS(ctx, src)
	return d, err
}

// --- the worker ---

const (
	maxProcessAttempts = 3
	// processLease is how long a claimed job is left alone before another try may take it.
	processLease = 30 * time.Minute
)

type processJob struct {
	id, albumID, kind, objectKey, previewKey string
	attempts                                 int
}

// claimProcessing takes the oldest file of a kind ("photo", "video", or "" for any) that needs
// processing, leasing it for processLease. FOR UPDATE SKIP LOCKED lets many loops claim at once
// without ever taking the same file.
func (a *App) claimProcessing(ctx context.Context, kind string) (*processJob, error) {
	var j processJob
	err := a.db.QueryRow(ctx, `UPDATE media SET process_attempts = process_attempts + 1, process_after = now() + $1::interval
		WHERE id = (SELECT id FROM media WHERE status = 'ready' AND processing = 'pending' AND process_after <= now()
			AND ($2 = '' OR kind = $2)
			ORDER BY created_at LIMIT 1 FOR UPDATE SKIP LOCKED)
		RETURNING id, album_id, kind, object_key, preview_key, process_attempts`, fmt.Sprintf("%d seconds", int(processLease.Seconds())), kind).
		Scan(&j.id, &j.albumID, &j.kind, &j.objectKey, &j.previewKey, &j.attempts)
	if isNoRows(err) {
		return nil, nil
	}
	return &j, err
}

// startWorkers runs the media worker as two lanes, so a photo never waits behind a video: photos
// are quick and light (they run several at a time), videos are slow and take the CPU (one at a time
// by default). The sizes come from PHOTO_WORKERS and VIDEO_WORKERS.
func (a *App) startWorkers(ctx context.Context, photos, videos int) {
	a.wake = map[string]chan struct{}{"photo": make(chan struct{}, photos), "video": make(chan struct{}, videos)}
	for i := 0; i < photos; i++ {
		go a.processLoop(ctx, "photo")
	}
	for i := 0; i < videos; i++ {
		go a.processLoop(ctx, "video")
	}
	a.log.Info("media worker started", "photo_workers", photos, "video_workers", videos)
}

// processLoop runs until ctx ends, taking one file of its kind at a time. wake makes it look again
// at once (a file just finished uploading).
func (a *App) processLoop(ctx context.Context, kind string) {
	for {
		j, err := a.claimProcessing(ctx, kind)
		if err != nil && ctx.Err() == nil {
			a.log.Warn("claim processing", "kind", kind, "err", err)
		}
		if j != nil {
			a.processOne(ctx, j)
			continue
		}
		select {
		case <-ctx.Done():
			return
		case <-a.wake[kind]:
		case <-time.After(10 * time.Second):
		}
	}
}

// wakeWorker tells the loops of a kind that there is new work, without waiting.
func (a *App) wakeWorker(kind string) {
	ch := a.wake[kind]
	for i := 0; i < cap(ch); i++ {
		select {
		case ch <- struct{}{}:
		default:
			return
		}
	}
}

func (a *App) processOne(ctx context.Context, j *processJob) {
	start := time.Now()
	err := a.processFile(ctx, j)
	if err == nil {
		a.log.Info("processed", "media", j.id, "kind", j.kind, "took", time.Since(start).Round(100*time.Millisecond))
		return
	}
	a.log.Warn("process failed", "media", j.id, "attempt", j.attempts, "err", err)
	state, after := "pending", time.Duration(j.attempts)*2*time.Minute
	if j.attempts >= maxProcessAttempts {
		state = "failed"
	}
	msg := err.Error()
	if len(msg) > 500 {
		msg = msg[:500]
	}
	if _, err := a.db.Exec(context.WithoutCancel(ctx), `UPDATE media SET processing = $2, process_error = $3, process_after = now() + $4::interval WHERE id = $1`,
		j.id, state, msg, fmt.Sprintf("%d seconds", int(after.Seconds()))); err != nil {
		a.log.Error("save process failure", "media", j.id, "err", err)
	}
}

func (a *App) processFile(ctx context.Context, j *processJob) error {
	timeout := 3 * time.Minute
	if j.kind == "video" {
		timeout = 25 * time.Minute
	}
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	dir, err := os.MkdirTemp("", "albums-media-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(dir)
	src := filepath.Join(dir, "original"+filepath.Ext(j.objectKey))
	if err := a.store.Download(ctx, j.objectKey, src); err != nil {
		return fmt.Errorf("download: %w", err)
	}
	var d Derived
	if j.kind == "video" {
		d, err = a.proc.Video(ctx, src, dir)
	} else {
		d, err = a.proc.Photo(ctx, src, dir)
	}
	if err != nil {
		return err
	}
	base := derivedBase(j.albumID, j.id)
	keys := map[string]string{}
	for name, f := range map[string]string{"thumb.webp": d.Thumb, "display.webp": d.Display, "poster.webp": d.Poster, "video.mp4": d.Video} {
		if f == "" {
			continue
		}
		ctype := "image/webp"
		if strings.HasSuffix(name, ".mp4") {
			ctype = "video/mp4"
		}
		if err := a.store.PutFile(ctx, base+name, f, ctype); err != nil {
			return fmt.Errorf("upload %s: %w", name, err)
		}
		keys[name] = base + name
	}
	var dur *float64
	if d.Duration > 0 {
		dur = &d.Duration
	}
	tag, err := a.db.Exec(ctx, `UPDATE media SET processing = 'done', processed_at = now(), process_error = '',
		thumb_key = $2, display_key = $3, poster_key = $4, video_key = $5, placeholder = $6, width = $7, height = $8, duration_s = $9, preview_key = '',
		taken_at = CASE WHEN taken_guessed THEN coalesce($10, taken_at) ELSE coalesce(taken_at, $10) END,
		taken_guessed = taken_guessed AND $10::timestamptz IS NULL,
		lat = CASE WHEN lat IS NULL THEN $11 ELSE lat END, lng = CASE WHEN lat IS NULL THEN $12 ELSE lng END
		WHERE id = $1`, j.id, keys["thumb.webp"], keys["display.webp"], keys["poster.webp"], keys["video.mp4"], d.Placeholder, d.Width, d.Height, dur, d.TakenAt, d.Lat, d.Lng)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		// Deleted while it was being processed: drop what was just made.
		_ = a.store.Remove(context.WithoutCancel(ctx), mapValues(keys))
		return nil
	}
	// The low-res preview from the phone isn't needed anymore.
	if j.previewKey != "" {
		_ = a.store.Remove(context.WithoutCancel(ctx), []string{j.previewKey})
	}
	// Neither the app nor the file knew when it was taken: an old photo of the album's day, maybe.
	if err := a.guessTaken(ctx, `m2.id = $1`, j.id); err != nil {
		a.log.Warn("guess taken", "media", j.id, "err", err)
	}
	return nil
}

// derivedBase is where a file's optimized versions live. The original stays under originals/.
func derivedBase(albumID, mediaID string) string { return "derived/" + albumID + "/" + mediaID + "/" }

func mapValues(m map[string]string) []string {
	out := make([]string, 0, len(m))
	for _, v := range m {
		out = append(out, v)
	}
	return out
}
