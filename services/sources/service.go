package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"golang.org/x/sync/singleflight"
)

const (
	sourcesCacheTTL      = 20 * time.Minute
	staleGraceWindow     = 24 * time.Hour
	defaultProviderWait  = 4000 * time.Millisecond
)

type SourcesResponse struct {
	Schema    int      `json:"schema"`
	ID        string   `json:"id"`
	Kind      string   `json:"kind"`
	Sources   []Source `json:"sources"`
	Responded int      `json:"providersResponded"`
	Failed    int      `json:"providersFailed"`
}

type AvailabilityResponse struct {
	Schema int    `json:"schema"`
	ID     string `json:"id"`
	Kind   string `json:"kind"`
	Status string `json:"status"`
}

type Service struct {
	cache           *Cache
	client          *http.Client
	providers       []ProviderConfig
	providerTimeout time.Duration
	rules           *RulesStore
	reports         *ReportStore
	sf              singleflight.Group
}

func NewService(cache *Cache, client *http.Client, providers []ProviderConfig, providerTimeout time.Duration) *Service {
	if client == nil {
		client = &http.Client{Timeout: 8 * time.Second}
	}
	if providerTimeout <= 0 {
		providerTimeout = defaultProviderWait
	}
	var reports *ReportStore
	if cache != nil {
		reports, _ = NewReportStore(cache, "")
	}
	return &Service{
		cache:           cache,
		client:          client,
		providers:       providers,
		providerTimeout: providerTimeout,
		rules:           NewRulesStore("", defaultRulesReloadPeriod),
		reports:         reports,
	}
}

func (s *Service) SetReportStore(reports *ReportStore) {
	s.reports = reports
}

func (s *Service) SetRulesStore(rules *RulesStore) {
	if rules == nil {
		s.rules = NewRulesStore("", defaultRulesReloadPeriod)
		return
	}
	s.rules = rules
}

func (s *Service) Routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", s.handleHealth)
	mux.HandleFunc("GET /readyz", s.handleReady)
	mux.HandleFunc("GET /v1/source-rules", s.handleSourceRules)
	mux.HandleFunc("POST /v1/source-reports", s.handleSourceReport)
	mux.HandleFunc("GET /v1/sources/movie/{id}", s.handleMovieSources)
	mux.HandleFunc("GET /v1/sources/tv/{id}/{season}/{episode}", s.handleTVSources)
	mux.HandleFunc("GET /v1/availability/{kind}/{id}", s.handleAvailability)
	return mux
}

func (s *Service) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, "BYPASS", map[string]any{"ok": true, "service": "isme-sources"})
}

func (s *Service) handleReady(w http.ResponseWriter, r *http.Request) {
	if err := s.cache.Ping(r.Context()); err != nil {
		writeJSON(w, http.StatusServiceUnavailable, "BYPASS", map[string]any{"ok": false, "error": "cache unavailable"})
		return
	}
	writeJSON(w, http.StatusOK, "BYPASS", map[string]any{
		"ok":        true,
		"providers": len(s.providers),
	})
}

func (s *Service) handleMovieSources(w http.ResponseWriter, r *http.Request) {
	id := normalizeIMDb(r.PathValue("id"))
	if !reIMDbID.MatchString(id) {
		writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid movie imdb id"})
		return
	}
	q := ProviderQuery{
		Kind:   "movie",
		IMDbID: id,
		Title:  strings.TrimSpace(r.URL.Query().Get("title")),
		Year:   strings.TrimSpace(r.URL.Query().Get("year")),
	}
	s.serveSources(w, r, q)
}

func (s *Service) handleTVSources(w http.ResponseWriter, r *http.Request) {
	id := normalizeIMDb(r.PathValue("id"))
	season, err1 := strconv.Atoi(r.PathValue("season"))
	episode, err2 := strconv.Atoi(r.PathValue("episode"))
	if !reIMDbID.MatchString(id) || err1 != nil || err2 != nil || season < 0 || season > 99999 || episode < 1 || episode > 99999 {
		writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid episode id"})
		return
	}
	q := ProviderQuery{
		Kind:    "series",
		IMDbID:  id,
		Season:  season,
		Episode: episode,
		Title:   strings.TrimSpace(r.URL.Query().Get("title")),
	}
	s.serveSources(w, r, q)
}

func (s *Service) handleAvailability(w http.ResponseWriter, r *http.Request) {
	kind := strings.ToLower(strings.TrimSpace(r.PathValue("kind")))
	rawID := strings.TrimSpace(r.PathValue("id"))
	var q ProviderQuery
	switch kind {
	case "movie":
		id := normalizeIMDb(rawID)
		if !reIMDbID.MatchString(id) {
			writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid movie id"})
			return
		}
		q = ProviderQuery{Kind: "movie", IMDbID: id}
	case "tv", "series":
		parts := strings.Split(strings.TrimPrefix(rawID, "imdb:"), ":")
		if len(parts) != 3 || !reIMDbID.MatchString(parts[0]) {
			writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid series episode id"})
			return
		}
		season, err1 := strconv.Atoi(parts[1])
		episode, err2 := strconv.Atoi(parts[2])
		if err1 != nil || err2 != nil || season < 0 || episode < 1 {
			writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid season or episode"})
			return
		}
		q = ProviderQuery{Kind: "series", IMDbID: parts[0], Season: season, Episode: episode}
	default:
		writeJSON(w, http.StatusBadRequest, "BYPASS", map[string]any{"error": "invalid kind"})
		return
	}

	payload, cacheHeader, err := s.resolveCached(r.Context(), q)
	status := "unverified"
	if err == nil {
		var resp SourcesResponse
		if json.Unmarshal(payload, &resp) == nil {
			status = classifyAvailability(resp)
		}
	}
	writeJSON(w, http.StatusOK, cacheHeader, AvailabilityResponse{
		Schema: 1,
		ID:     q.StreamID(),
		Kind:   q.Kind,
		Status: status,
	})
}

func classifyAvailability(resp SourcesResponse) string {
	if len(resp.Sources) > 0 {
		for _, src := range resp.Sources {
			if src.Seeders > 0 || src.Transport == "http" {
				return "found"
			}
		}
		return "limited"
	}
	if resp.Failed > 0 {
		return "unverified"
	}
	return "unavailable"
}

func (s *Service) serveSources(w http.ResponseWriter, r *http.Request, q ProviderQuery) {
	payload, cacheHeader, err := s.resolveCached(r.Context(), q)
	if err != nil {
		writeJSON(w, http.StatusBadGateway, "MISS", map[string]any{"error": "source providers unavailable"})
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Sources-Cache", cacheHeader)
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(payload)
}

func (s *Service) resolveCached(ctx context.Context, q ProviderQuery) ([]byte, string, error) {
	cacheKey := fmt.Sprintf("v1:%s:%s", q.Kind, q.StreamID())
	now := time.Now().UTC()

	var stale []byte
	if entry, err := s.cache.Get(ctx, cacheKey); err == nil && entry != nil {
		if now.Before(entry.ExpiresAt) {
			return entry.Payload, "HIT", nil
		}
		if now.Before(entry.ExpiresAt.Add(staleGraceWindow)) {
			stale = entry.Payload
		}
	}

	type sfResult struct {
		payload []byte
		header  string
	}
	val, err, _ := s.sf.Do(cacheKey, func() (any, error) {
		fetchCtx, cancel := context.WithTimeout(context.Background(), s.providerTimeout+1500*time.Millisecond)
		defer cancel()
		sources, responded, failed := fetchAllProviders(fetchCtx, s.client, s.providers, q, s.providerTimeout)
		if responded == 0 {
			if len(stale) > 0 {
				return sfResult{payload: stale, header: "STALE"}, nil
			}
			return nil, fmt.Errorf("all providers failed")
		}
		resp := SourcesResponse{
			Schema:    1,
			ID:        q.StreamID(),
			Kind:      q.Kind,
			Sources:   sources,
			Responded: responded,
			Failed:    failed,
		}
		data, err := json.Marshal(resp)
		if err != nil {
			return nil, err
		}
		// Cache empty responses briefly (3 min) so a transient miss doesn't stick for 20 min.
		ttl := sourcesCacheTTL
		if len(sources) == 0 {
			ttl = 3 * time.Minute
		}
		_ = s.cache.Set(context.Background(), cacheKey, data, ttl)
		return sfResult{payload: data, header: "MISS"}, nil
	})
	if err != nil {
		return nil, "MISS", err
	}
	res := val.(sfResult)
	return res.payload, res.header, nil
}

func normalizeIMDb(raw string) string {
	return strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(raw), "imdb:"))
}

func writeJSON(w http.ResponseWriter, code int, cacheHeader string, body any) {
	data, _ := json.Marshal(body)
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Sources-Cache", cacheHeader)
	w.WriteHeader(code)
	_, _ = w.Write(data)
}
