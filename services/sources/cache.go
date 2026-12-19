package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	_ "modernc.org/sqlite"
)

const (
	maxCacheEntries = 2000
	maxEntryBytes   = 512 * 1024
)

type cacheEntry struct {
	Payload   []byte
	UpdatedAt time.Time
	ExpiresAt time.Time
}

type Cache struct {
	db *sql.DB
}

func OpenCache(path string) (*Cache, error) {
	if path == "" {
		path = ":memory:"
	}
	db, err := sql.Open("sqlite", path)
	if err != nil {
		return nil, fmt.Errorf("open sqlite: %w", err)
	}
	db.SetMaxOpenConns(1)
	db.SetMaxIdleConns(1)

	pragmas := []string{
		"PRAGMA journal_mode=WAL;",
		"PRAGMA synchronous=NORMAL;",
		"PRAGMA busy_timeout=3000;",
		"PRAGMA temp_store=MEMORY;",
	}
	for _, p := range pragmas {
		if _, err := db.Exec(p); err != nil {
			_ = db.Close()
			return nil, fmt.Errorf("sqlite pragma %q: %w", p, err)
		}
	}
	const schema = `
CREATE TABLE IF NOT EXISTS source_cache (
	cache_key TEXT PRIMARY KEY,
	payload BLOB NOT NULL,
	updated_at INTEGER NOT NULL,
	expires_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_source_cache_updated ON source_cache(updated_at);
`
	if _, err := db.Exec(schema); err != nil {
		_ = db.Close()
		return nil, fmt.Errorf("init schema: %w", err)
	}
	return &Cache{db: db}, nil
}

func (c *Cache) Close() error {
	if c == nil || c.db == nil {
		return nil
	}
	return c.db.Close()
}

func (c *Cache) Ping(ctx context.Context) error {
	if c == nil || c.db == nil {
		return errors.New("cache closed")
	}
	return c.db.PingContext(ctx)
}

func (c *Cache) Get(ctx context.Context, key string) (*cacheEntry, error) {
	if c == nil || c.db == nil {
		return nil, nil
	}
	var payload []byte
	var updated, expires int64
	err := c.db.QueryRowContext(ctx,
		`SELECT payload, updated_at, expires_at FROM source_cache WHERE cache_key = ?`, key,
	).Scan(&payload, &updated, &expires)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &cacheEntry{
		Payload:   payload,
		UpdatedAt: time.Unix(updated, 0).UTC(),
		ExpiresAt: time.Unix(expires, 0).UTC(),
	}, nil
}

func (c *Cache) Set(ctx context.Context, key string, payload []byte, ttl time.Duration) error {
	if c == nil || c.db == nil || len(payload) == 0 || len(payload) > maxEntryBytes {
		return nil
	}
	now := time.Now().UTC()
	exp := now.Add(ttl)
	_, err := c.db.ExecContext(ctx, `
INSERT INTO source_cache (cache_key, payload, updated_at, expires_at)
VALUES (?, ?, ?, ?)
ON CONFLICT(cache_key) DO UPDATE SET
	payload = excluded.payload,
	updated_at = excluded.updated_at,
	expires_at = excluded.expires_at
`, key, payload, now.Unix(), exp.Unix())
	if err != nil {
		return err
	}
	_, _ = c.db.ExecContext(ctx, `
DELETE FROM source_cache
WHERE cache_key IN (
	SELECT cache_key FROM source_cache
	ORDER BY updated_at DESC
	LIMIT -1 OFFSET ?
)`, maxCacheEntries)
	return nil
}
