package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"
)

const (
	sourceRulesSchema        = 1
	maxSourceRulesBytes      = 64 * 1024
	defaultRulesTTLSeconds   = 900
	minRulesTTLSeconds       = 60
	maxRulesTTLSeconds       = 86400
	defaultRulesReloadPeriod = 30 * time.Second
)

type SourceRules struct {
	Schema     int                  `json:"schema"`
	UpdatedAt  string               `json:"updatedAt,omitempty"`
	TTLSeconds int                  `json:"ttlSeconds"`
	Global     GlobalRules          `json:"global"`
	Titles     map[string]TitleRule `json:"titles"`
}

type GlobalRules struct {
	BoostTokens  []string `json:"boostTokens,omitempty"`
	DemoteTokens []string `json:"demoteTokens,omitempty"`
	BlockTokens  []string `json:"blockTokens,omitempty"`
}

type TitleRule struct {
	MatchTitle  string       `json:"matchTitle,omitempty"`
	Prefer      []PreferRule `json:"prefer,omitempty"`
	BlockHashes []string     `json:"blockHashes,omitempty"`
	BlockTokens []string     `json:"blockTokens,omitempty"`
}

type PreferRule struct {
	AllTokens []string `json:"allTokens,omitempty"`
	InfoHash  string   `json:"infoHash,omitempty"`
}

type rulesSnapshot struct {
	rules SourceRules
	raw   []byte
	etag  string
}

type RulesStore struct {
	path          string
	checkInterval time.Duration

	mu          sync.RWMutex
	snap        rulesSnapshot
	lastCheck   time.Time
	lastModTime time.Time
	lastSize    int64
	loadedFile  bool
}

func defaultSourceRules() SourceRules {
	return SourceRules{
		Schema:     sourceRulesSchema,
		TTLSeconds: defaultRulesTTLSeconds,
		Global:     GlobalRules{},
		Titles:     map[string]TitleRule{},
	}
}

func buildRulesSnapshot(rules SourceRules) (rulesSnapshot, error) {
	raw, err := json.Marshal(rules)
	if err != nil {
		return rulesSnapshot{}, err
	}
	if len(raw) > maxSourceRulesBytes {
		return rulesSnapshot{}, fmt.Errorf("source rules exceed %d bytes", maxSourceRulesBytes)
	}
	sum := sha256.Sum256(raw)
	etag := `"` + hex.EncodeToString(sum[:]) + `"`
	return rulesSnapshot{
		rules: rules,
		raw:   raw,
		etag:  etag,
	}, nil
}

func parseAndValidateSourceRules(data []byte) (SourceRules, error) {
	if len(data) == 0 {
		return SourceRules{}, fmt.Errorf("source rules payload is empty")
	}
	if len(data) > maxSourceRulesBytes {
		return SourceRules{}, fmt.Errorf("source rules exceed %d bytes", maxSourceRulesBytes)
	}
	var rules SourceRules
	if err := json.Unmarshal(data, &rules); err != nil {
		return SourceRules{}, fmt.Errorf("parse source rules json: %w", err)
	}
	if rules.Schema != sourceRulesSchema {
		return SourceRules{}, fmt.Errorf("unsupported source rules schema %d (want %d)", rules.Schema, sourceRulesSchema)
	}
	if rules.TTLSeconds == 0 {
		rules.TTLSeconds = defaultRulesTTLSeconds
	}
	if rules.TTLSeconds < minRulesTTLSeconds || rules.TTLSeconds > maxRulesTTLSeconds {
		return SourceRules{}, fmt.Errorf("ttlSeconds %d out of bounds [%d, %d]", rules.TTLSeconds, minRulesTTLSeconds, maxRulesTTLSeconds)
	}
	if rules.UpdatedAt != "" {
		if _, err := time.Parse(time.RFC3339, rules.UpdatedAt); err != nil {
			return SourceRules{}, fmt.Errorf("invalid updatedAt %q: %w", rules.UpdatedAt, err)
		}
	}
	rules.Global.BoostTokens = cleanTokens(rules.Global.BoostTokens)
	rules.Global.DemoteTokens = cleanTokens(rules.Global.DemoteTokens)
	rules.Global.BlockTokens = cleanTokens(rules.Global.BlockTokens)

	normalizedTitles := make(map[string]TitleRule, len(rules.Titles))
	for rawID, tr := range rules.Titles {
		id := normalizeIMDb(rawID)
		if !reIMDbID.MatchString(id) {
			return SourceRules{}, fmt.Errorf("invalid imdb id %q in titles", rawID)
		}
		tr.MatchTitle = strings.ToLower(strings.TrimSpace(tr.MatchTitle))
		tr.BlockTokens = cleanTokens(tr.BlockTokens)

		cleanHashes := make([]string, 0, len(tr.BlockHashes))
		for _, h := range tr.BlockHashes {
			h = strings.ToLower(strings.TrimSpace(h))
			if !reInfoHash.MatchString(h) {
				return SourceRules{}, fmt.Errorf("invalid blockHash %q for %s", h, id)
			}
			cleanHashes = append(cleanHashes, h)
		}
		tr.BlockHashes = cleanHashes

		cleanPrefer := make([]PreferRule, 0, len(tr.Prefer))
		for i, pr := range tr.Prefer {
			pr.AllTokens = cleanTokens(pr.AllTokens)
			pr.InfoHash = strings.ToLower(strings.TrimSpace(pr.InfoHash))
			if pr.InfoHash != "" && !reInfoHash.MatchString(pr.InfoHash) {
				return SourceRules{}, fmt.Errorf("invalid prefer[%d].infoHash %q for %s", i, pr.InfoHash, id)
			}
			if len(pr.AllTokens) == 0 && pr.InfoHash == "" {
				return SourceRules{}, fmt.Errorf("prefer[%d] for %s must specify allTokens or infoHash", i, id)
			}
			cleanPrefer = append(cleanPrefer, pr)
		}
		tr.Prefer = cleanPrefer
		normalizedTitles[id] = tr
	}
	rules.Titles = normalizedTitles
	return rules, nil
}

func cleanTokens(in []string) []string {
	if len(in) == 0 {
		return nil
	}
	out := make([]string, 0, len(in))
	for _, t := range in {
		t = strings.ToLower(strings.TrimSpace(t))
		if t != "" {
			out = append(out, t)
		}
	}
	return out
}

func NewRulesStore(path string, checkInterval time.Duration) *RulesStore {
	if checkInterval <= 0 {
		checkInterval = defaultRulesReloadPeriod
	}
	snap, err := buildRulesSnapshot(defaultSourceRules())
	if err != nil {
		panic(fmt.Sprintf("default source rules invalid: %v", err))
	}
	store := &RulesStore{
		path:          strings.TrimSpace(path),
		checkInterval: checkInterval,
		snap:          snap,
	}
	if store.path != "" {
		if err := store.Reload(); err != nil {
			log.Printf("source-rules: initial load of %s failed (%v); serving default rules", store.path, err)
		}
	}
	return store
}

// Reload forces a disk stat + conditional parse/swap. On error, the last valid snapshot is preserved.
func (rs *RulesStore) Reload() error {
	if rs.path == "" {
		return nil
	}
	rs.mu.Lock()
	defer rs.mu.Unlock()
	return rs.reloadLocked(time.Now())
}

func (rs *RulesStore) reloadLocked(now time.Time) error {
	rs.lastCheck = now
	info, err := os.Stat(rs.path)
	if err != nil {
		return err
	}
	if info.Size() > maxSourceRulesBytes {
		return fmt.Errorf("file size %d exceeds %d bytes", info.Size(), maxSourceRulesBytes)
	}
	if rs.loadedFile && info.ModTime().Equal(rs.lastModTime) && info.Size() == rs.lastSize {
		return nil
	}
	raw, err := os.ReadFile(rs.path)
	if err != nil {
		return err
	}
	rules, err := parseAndValidateSourceRules(raw)
	if err != nil {
		return err
	}
	snap, err := buildRulesSnapshot(rules)
	if err != nil {
		return err
	}
	rs.snap = snap
	rs.lastModTime = info.ModTime()
	rs.lastSize = info.Size()
	rs.loadedFile = true
	return nil
}

func (rs *RulesStore) Snapshot() rulesSnapshot {
	if rs == nil {
		snap, _ := buildRulesSnapshot(defaultSourceRules())
		return snap
	}
	now := time.Now()
	rs.mu.RLock()
	needsCheck := rs.path != "" && now.Sub(rs.lastCheck) >= rs.checkInterval
	snap := rs.snap
	rs.mu.RUnlock()

	if !needsCheck {
		return snap
	}

	rs.mu.Lock()
	defer rs.mu.Unlock()
	if now.Sub(rs.lastCheck) >= rs.checkInterval {
		if err := rs.reloadLocked(now); err != nil {
			log.Printf("source-rules: reload of %s failed (%v); keeping last valid rules", rs.path, err)
		}
	}
	return rs.snap
}

func (s *Service) handleSourceRules(w http.ResponseWriter, r *http.Request) {
	snap := s.rules.Snapshot()
	if s.reports != nil {
		if demoted, err := s.reports.DemotedHashes(r.Context(), time.Now().UTC()); err == nil && len(demoted) > 0 {
			snap = mergeCrowdDemotions(snap, demoted)
		}
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("ETag", snap.etag)
	w.Header().Set("Cache-Control", "public, max-age=300, stale-while-revalidate=3600")
	w.Header().Set("X-Rules-Schema", fmt.Sprintf("%d", snap.rules.Schema))

	if etagMatches(r.Header.Get("If-None-Match"), snap.etag) {
		w.WriteHeader(http.StatusNotModified)
		return
	}
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(snap.raw)
}

func etagMatches(ifNoneMatch, currentETag string) bool {
	if strings.TrimSpace(ifNoneMatch) == "" || currentETag == "" {
		return false
	}
	for _, part := range strings.Split(ifNoneMatch, ",") {
		candidate := strings.TrimSpace(part)
		if candidate == "*" {
			return true
		}
		candidate = strings.TrimPrefix(candidate, "W/")
		if candidate == currentETag {
			return true
		}
	}
	return false
}
