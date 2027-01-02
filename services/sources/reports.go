package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"sort"
	"strings"
	"sync"
	"time"
)

const (
	maxReportBodyBytes       = 4 * 1024
	defaultDemoteThreshold   = 5
	defaultDemoteWindow      = 24 * time.Hour
	defaultMaxReportsPerHour = 20
)

var allowedReportReasons = map[string]bool{
	"wrong_audio": true,
	"cam":         true,
	"out_of_sync": true,
	"broken":      true,
	"other":       true,
}

type SourceReportRequest struct {
	IMDbID   string `json:"imdbId"`
	InfoHash string `json:"infoHash"`
	Reason   string `json:"reason"`
}

type SourceReportResponse struct {
	OK            bool `json:"ok"`
	DistinctVotes int  `json:"distinctVotes"`
	Demoted       bool `json:"demoted"`
}

type ReportStore struct {
	db                *sql.DB
	salt              string
	demoteThreshold   int
	demoteWindow      time.Duration
	maxReportsPerHour int

	rlMu sync.Mutex
	rl   map[string][]time.Time
}

func NewReportStore(cache *Cache, salt string) (*ReportStore, error) {
	if cache == nil || cache.db == nil {
		return nil, fmt.Errorf("report store requires an open cache db")
	}
	if strings.TrimSpace(salt) == "" {
		buf := make([]byte, 16)
		_, _ = rand.Read(buf)
		salt = hex.EncodeToString(buf)
	}
	const schema = `
CREATE TABLE IF NOT EXISTS source_reports (
	imdb_id TEXT NOT NULL,
	info_hash TEXT NOT NULL,
	reporter_hash TEXT NOT NULL,
	reason TEXT NOT NULL,
	created_at INTEGER NOT NULL,
	PRIMARY KEY (imdb_id, info_hash, reporter_hash)
);
CREATE INDEX IF NOT EXISTS idx_source_reports_created ON source_reports(created_at);
CREATE INDEX IF NOT EXISTS idx_source_reports_imdb_hash ON source_reports(imdb_id, info_hash);
`
	if _, err := cache.db.Exec(schema); err != nil {
		return nil, fmt.Errorf("init source_reports schema: %w", err)
	}
	return &ReportStore{
		db:                cache.db,
		salt:              salt,
		demoteThreshold:   defaultDemoteThreshold,
		demoteWindow:      defaultDemoteWindow,
		maxReportsPerHour: defaultMaxReportsPerHour,
		rl:                make(map[string][]time.Time),
	}, nil
}

func (rs *ReportStore) hashReporter(rawIP string) string {
	sum := sha256.Sum256([]byte(rs.salt + "|" + strings.TrimSpace(rawIP)))
	return hex.EncodeToString(sum[:16])
}

func (rs *ReportStore) allowRate(reporterHash string, now time.Time) bool {
	rs.rlMu.Lock()
	defer rs.rlMu.Unlock()
	cutoff := now.Add(-1 * time.Hour)
	prev := rs.rl[reporterHash]
	kept := prev[:0]
	for _, ts := range prev {
		if ts.After(cutoff) {
			kept = append(kept, ts)
		}
	}
	if len(kept) >= rs.maxReportsPerHour {
		rs.rl[reporterHash] = kept
		return false
	}
	rs.rl[reporterHash] = append(kept, now)
	return true
}

func (rs *ReportStore) Record(ctx context.Context, imdbID, infoHash, reason, clientIP string, now time.Time) (int, bool, error) {
	if rs == nil || rs.db == nil {
		return 0, false, fmt.Errorf("report store unavailable")
	}
	reporter := rs.hashReporter(clientIP)
	_, err := rs.db.ExecContext(ctx, `
INSERT INTO source_reports (imdb_id, info_hash, reporter_hash, reason, created_at)
VALUES (?, ?, ?, ?, ?)
ON CONFLICT(imdb_id, info_hash, reporter_hash) DO UPDATE SET
	reason = excluded.reason,
	created_at = excluded.created_at
`, imdbID, infoHash, reporter, reason, now.Unix())
	if err != nil {
		return 0, false, err
	}
	cutoff := now.Add(-rs.demoteWindow).Unix()
	var count int
	if err := rs.db.QueryRowContext(ctx, `
SELECT COUNT(*) FROM source_reports
WHERE imdb_id = ? AND info_hash = ? AND created_at >= ?
`, imdbID, infoHash, cutoff).Scan(&count); err != nil {
		return 0, false, err
	}
	// Opportunistically prune reports older than 7 days.
	_, _ = rs.db.ExecContext(ctx, `DELETE FROM source_reports WHERE created_at < ?`, now.Add(-7*24*time.Hour).Unix())
	return count, count >= rs.demoteThreshold, nil
}

func (rs *ReportStore) DemotedHashes(ctx context.Context, now time.Time) (map[string][]string, error) {
	if rs == nil || rs.db == nil {
		return nil, nil
	}
	cutoff := now.Add(-rs.demoteWindow).Unix()
	rows, err := rs.db.QueryContext(ctx, `
SELECT imdb_id, info_hash
FROM source_reports
WHERE created_at >= ?
GROUP BY imdb_id, info_hash
HAVING COUNT(*) >= ?
ORDER BY imdb_id ASC, info_hash ASC
`, cutoff, rs.demoteThreshold)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[string][]string)
	for rows.Next() {
		var imdbID, hash string
		if err := rows.Scan(&imdbID, &hash); err != nil {
			return nil, err
		}
		out[imdbID] = append(out[imdbID], hash)
	}
	return out, rows.Err()
}

func clientIPFromRequest(r *http.Request) string {
	if cf := strings.TrimSpace(r.Header.Get("CF-Connecting-IP")); cf != "" {
		return cf
	}
	if xff := strings.TrimSpace(r.Header.Get("X-Forwarded-For")); xff != "" {
		if first, _, ok := strings.Cut(xff, ","); ok {
			return strings.TrimSpace(first)
		}
		return xff
	}
	host, _, err := net.SplitHostPort(strings.TrimSpace(r.RemoteAddr))
	if err == nil && host != "" {
		return host
	}
	return strings.TrimSpace(r.RemoteAddr)
}

func (s *Service) handleSourceReport(w http.ResponseWriter, r *http.Request) {
	if s.reports == nil {
		writeJSON(w, http.StatusServiceUnavailable, "BYPASS", map[string]any{"error": "reporting unavailable"})
		return
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, maxReportBodyBytes+1))
	if err != nil {
		writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid body"})
		return
	}
	if len(body) > maxReportBodyBytes {
		writeJSON(w, http.StatusRequestEntityTooLarge, "BYPASS", map[string]any{"error": "payload too large"})
		return
	}
	var req SourceReportRequest
	if err := json.Unmarshal(body, &req); err != nil {
		writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "malformed json"})
		return
	}
	imdbID := normalizeIMDb(req.IMDbID)
	infoHash := strings.ToLower(strings.TrimSpace(req.InfoHash))
	reason := strings.ToLower(strings.TrimSpace(req.Reason))
	if reason == "" {
		reason = "other"
	}
	if !reIMDbID.MatchString(imdbID) {
		writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid imdbId"})
		return
	}
	if !reInfoHash.MatchString(infoHash) {
		writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid infoHash"})
		return
	}
	if !allowedReportReasons[reason] {
		writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid reason"})
		return
	}

	now := time.Now().UTC()
	ip := clientIPFromRequest(r)
	if !s.reports.allowRate(s.reports.hashReporter(ip), now) {
		writeJSON(w, http.StatusTooManyRequests, "BYPASS", map[string]any{"error": "rate limit exceeded"})
		return
	}
	votes, demoted, err := s.reports.Record(r.Context(), imdbID, infoHash, reason, ip, now)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, "BYPASS", map[string]any{"error": "could not record report"})
		return
	}
	writeJSON(w, http.StatusAccepted, "BYPASS", SourceReportResponse{
		OK:            true,
		DistinctVotes: votes,
		Demoted:       demoted,
	})
}

func mergeCrowdDemotions(base rulesSnapshot, demoted map[string][]string) rulesSnapshot {
	if len(demoted) == 0 {
		return base
	}
	cloned := base.rules
	titles := make(map[string]TitleRule, len(base.rules.Titles)+len(demoted))
	for k, v := range base.rules.Titles {
		cp := v
		cp.BlockHashes = append([]string(nil), v.BlockHashes...)
		titles[k] = cp
	}
	for imdbID, hashes := range demoted {
		tr := titles[imdbID]
		seen := make(map[string]bool, len(tr.BlockHashes)+len(hashes))
		for _, h := range tr.BlockHashes {
			seen[h] = true
		}
		for _, h := range hashes {
			if !seen[h] {
				seen[h] = true
				tr.BlockHashes = append(tr.BlockHashes, h)
			}
		}
		sort.Strings(tr.BlockHashes)
		titles[imdbID] = tr
	}
	cloned.Titles = titles
	merged, err := buildRulesSnapshot(cloned)
	if err != nil {
		return base
	}
	return merged
}
