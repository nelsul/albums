package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"net/url"
	"strconv"
	"sync"
	"time"

	"github.com/minio/minio-go/v7"
	"github.com/minio/minio-go/v7/pkg/credentials"
)

// Store keeps photos and videos in an S3-compatible bucket: Cloudflare R2 in production,
// SeaweedFS in local development. Objects are private. The apps upload straight to the
// bucket with presigned multipart URLs, so big videos never pass through this server, and
// they read with presigned GET URLs. Tests use a fake.
type Store interface {
	// NewUpload starts a multipart upload and returns its id.
	NewUpload(ctx context.Context, key, contentType string) (string, error)
	// PartURL is a presigned PUT for one part (numbered from 1) of an upload.
	PartURL(ctx context.Context, key, uploadID string, part int) (string, error)
	// Complete joins the parts the app sent. etags are the parts' ETag headers, in order.
	Complete(ctx context.Context, key, uploadID string, etags []string) error
	Abort(ctx context.Context, key, uploadID string) error
	// Size is the stored object's size in bytes.
	Size(ctx context.Context, key string) (int64, error)
	// GetURL is a presigned GET for an object.
	GetURL(ctx context.Context, key string) (string, error)
	Remove(ctx context.Context, keys []string) error
	// Download copies an object to a local file (the media worker reads originals this way).
	Download(ctx context.Context, key, dest string) error
	// PutFile and PutBytes store the optimized versions and previews.
	PutFile(ctx context.Context, key, path, contentType string) error
	PutBytes(ctx context.Context, key string, data []byte, contentType string) error
}

const (
	// partURLTTL is how long a part URL works. The app asks for more as it goes.
	partURLTTL = time.Hour
	// getURLTTL is how long a read URL works. URLs are signed once per UTC day (see
	// s3Store.GetURL), so they stay the same all day and the apps can cache by them.
	getURLTTL = 48 * time.Hour
)

type s3Store struct {
	core   *minio.Core
	bucket string

	mu   sync.Mutex
	gets map[string]signedURL // key → today's GET URL
}

type signedURL struct {
	url string
	day string
}

func newS3Store(ctx context.Context, cfg Config) (*s3Store, error) {
	core, err := minio.NewCore(cfg.S3Endpoint, &minio.Options{
		Creds:  credentials.NewStaticV4(cfg.S3AccessKey, cfg.S3SecretKey, ""),
		Secure: cfg.S3UseSSL,
		Region: cfg.S3Region,
	})
	if err != nil {
		return nil, err
	}
	if cfg.S3CreateBucket {
		exists, err := core.BucketExists(ctx, cfg.S3Bucket)
		if err != nil {
			return nil, err
		}
		if !exists {
			if err := core.MakeBucket(ctx, cfg.S3Bucket, minio.MakeBucketOptions{Region: cfg.S3Region}); err != nil {
				return nil, err
			}
		}
	}
	return &s3Store{core: core, bucket: cfg.S3Bucket, gets: map[string]signedURL{}}, nil
}

func (s *s3Store) NewUpload(ctx context.Context, key, contentType string) (string, error) {
	return s.core.NewMultipartUpload(ctx, s.bucket, key, minio.PutObjectOptions{ContentType: contentType})
}

func (s *s3Store) PartURL(ctx context.Context, key, uploadID string, part int) (string, error) {
	q := url.Values{"partNumber": {strconv.Itoa(part)}, "uploadId": {uploadID}}
	u, err := s.core.Presign(ctx, "PUT", s.bucket, key, partURLTTL, q)
	if err != nil {
		return "", err
	}
	return u.String(), nil
}

func (s *s3Store) Complete(ctx context.Context, key, uploadID string, etags []string) error {
	parts := make([]minio.CompletePart, len(etags))
	for i, e := range etags {
		parts[i] = minio.CompletePart{PartNumber: i + 1, ETag: e}
	}
	_, err := s.core.CompleteMultipartUpload(ctx, s.bucket, key, uploadID, parts, minio.PutObjectOptions{})
	return err
}

func (s *s3Store) Abort(ctx context.Context, key, uploadID string) error {
	return s.core.AbortMultipartUpload(ctx, s.bucket, key, uploadID)
}

func (s *s3Store) Size(ctx context.Context, key string) (int64, error) {
	info, err := s.core.StatObject(ctx, s.bucket, key, minio.StatObjectOptions{})
	if err != nil {
		return 0, err
	}
	return info.Size, nil
}

func (s *s3Store) GetURL(ctx context.Context, key string) (string, error) {
	day := time.Now().UTC().Format(time.DateOnly)
	s.mu.Lock()
	if g, ok := s.gets[key]; ok && g.day == day {
		s.mu.Unlock()
		return g.url, nil
	}
	s.mu.Unlock()
	u, err := s.core.Presign(ctx, "GET", s.bucket, key, getURLTTL, nil)
	if err != nil {
		return "", err
	}
	s.mu.Lock()
	if len(s.gets) > 50000 {
		s.gets = map[string]signedURL{}
	}
	s.gets[key] = signedURL{url: u.String(), day: day}
	s.mu.Unlock()
	return u.String(), nil
}

func (s *s3Store) Download(ctx context.Context, key, dest string) error {
	return s.core.FGetObject(ctx, s.bucket, key, dest, minio.GetObjectOptions{})
}

// derived files never change (a new version gets a new key), so clients may cache them forever.
const immutable = "public, max-age=31536000, immutable"

func (s *s3Store) PutFile(ctx context.Context, key, path, contentType string) error {
	_, err := s.core.FPutObject(ctx, s.bucket, key, path, minio.PutObjectOptions{ContentType: contentType, CacheControl: immutable})
	return err
}

func (s *s3Store) PutBytes(ctx context.Context, key string, data []byte, contentType string) error {
	_, err := s.core.Client.PutObject(ctx, s.bucket, key, bytes.NewReader(data), int64(len(data)), minio.PutObjectOptions{ContentType: contentType, CacheControl: immutable})
	return err
}

func (s *s3Store) Remove(ctx context.Context, keys []string) error {
	var errs []error
	for _, k := range keys {
		if err := s.core.RemoveObject(ctx, s.bucket, k, minio.RemoveObjectOptions{}); err != nil {
			errs = append(errs, fmt.Errorf("%s: %w", k, err))
		}
	}
	return errors.Join(errs...)
}
