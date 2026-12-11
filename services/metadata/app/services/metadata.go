package services

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/sync/singleflight"
	"golang.org/x/time/rate"
	_ "modernc.org/sqlite"
)

const maxBody = 256 * 1024

var regions = []string{"GLOBAL", "PH", "US", "GB", "KR", "JP", "IN", "ID", "BR"}
var errBusy = errors.New("upstream unavailable")

type Service struct {
	db           *sql.DB
	mode, token  string
	client       *http.Client
	base         string
	rate         *rate.Limiter
	sem          chan struct{}
	requests     chan struct{}
	fills        chan struct{}
	flights      singleflight.Group
	mu           sync.Mutex
	blockedUntil time.Time
}

func Open(path, token, mode string) (*Service, error) {
	if mode == "" {
		mode = "fixture"
	}
	if mode != "fixture" && mode != "live" {
		return nil, errors.New("invalid metadata mode")
	}
	if mode == "live" && strings.TrimSpace(token) == "" {
		return nil, errors.New("live mode requires TMDB_READ_TOKEN")
	}
	if path == "" {
		path = "metadata.db"
	}
	db, e := sql.Open("sqlite", path)
	if e != nil {
		return nil, e
	}
	db.SetMaxOpenConns(1)
	for _, q := range []string{"PRAGMA journal_mode=WAL", "PRAGMA busy_timeout=3000", "PRAGMA max_page_count=32768", "PRAGMA wal_autocheckpoint=100", "CREATE TABLE IF NOT EXISTS cache (key TEXT PRIMARY KEY, body BLOB NOT NULL, expires INTEGER NOT NULL, saved INTEGER NOT NULL)"} {
		if _, e = db.Exec(q); e != nil {
			db.Close()
			return nil, e
		}
	}
	return &Service{db: db, mode: mode, token: token, base: "https://api.themoviedb.org/3", client: &http.Client{Timeout: 6 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}, rate: rate.NewLimiter(5, 2), sem: make(chan struct{}, 4), requests: make(chan struct{}, 64), fills: make(chan struct{}, 16)}, nil
}
func (s *Service) Close()    { s.db.Close() }
func jsonBytes(v any) []byte { b, _ := json.Marshal(v); return b }
func failure(code int, msg string) (int, []byte, string) {
	return code, jsonBytes(map[string]string{"error": msg}), "BYPASS"
}

type request struct {
	kind, region, id, season, q, page string
	ttl                               time.Duration
}

func validID(s string) bool {
	n, e := strconv.Atoi(s)
	return e == nil && n > 0 && n <= 2147483647 && strconv.Itoa(n) == s
}
func parse(r *http.Request) (request, error) {
	p := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	q, e := url.ParseQuery(r.URL.RawQuery)
	if e != nil || len(r.URL.RawQuery) > 1024 {
		return request{}, errors.New("invalid query")
	}
	a := request{region: "GLOBAL", page: "1", ttl: time.Hour}
	allowed := map[string]bool{}
	switch {
	case r.URL.Path == "/v1/catalog/home":
		a.kind = "home"
		allowed["region"] = true
		if q.Get("region") != "" {
			a.region = q.Get("region")
		}
		if a.region != "GLOBAL" {
			a.ttl = 2 * time.Hour
		}
		ok := false
		for _, v := range regions {
			if v == a.region {
				ok = true
			}
		}
		if !ok {
			return a, errors.New("unsupported region")
		}
	case r.URL.Path == "/v1/platforms" || r.URL.Path == "/v1/catalog/platform" || r.URL.Path == "/v1/platform/availability":
		if err := parsePlatform(r.URL.Path, q, &a, allowed); err != nil {
			return a, err
		}
	case r.URL.Path == "/v1/genres":
		a.kind = "genres"
		a.ttl = 7 * 24 * time.Hour
	case r.URL.Path == "/v1/search":
		a.kind = "search"
		a.q = strings.TrimSpace(q.Get("q"))
		if len(a.q) < 1 || len(a.q) > 120 {
			return a, errors.New("invalid search")
		}
		allowed["q"] = true
		allowed["page"] = true
		if q.Get("page") != "" {
			a.page = q.Get("page")
		}
		n, e := strconv.Atoi(a.page)
		if e != nil || n < 1 || n > 10 || strconv.Itoa(n) != a.page {
			return a, errors.New("invalid page")
		}
	case len(p) == 3 && p[0] == "v1" && (p[1] == "movies" || p[1] == "tv") && validID(p[2]):
		a.kind = p[1]
		a.id = p[2]
		a.ttl = 24 * time.Hour
		if a.kind == "tv" {
			a.ttl = 6 * time.Hour
		}
	case len(p) == 5 && p[0] == "v1" && p[1] == "tv" && p[3] == "seasons" && validID(p[2]):
		a.kind = "season"
		a.id = p[2]
		a.season = p[4]
		n, e := strconv.Atoi(a.season)
		if e != nil || n < 0 || n > 999 || strconv.Itoa(n) != a.season {
			return a, errors.New("invalid season")
		}
		a.ttl = 6 * time.Hour
	default:
		return a, errors.New("invalid endpoint or ID")
	}
	for k, v := range q {
		if !allowed[k] || len(v) != 1 {
			return a, errors.New("unexpected or duplicate query")
		}
	}
	return a, nil
}
func (s *Service) Handle(r *http.Request) (int, []byte, string) {
	if r.Method != "GET" {
		return failure(405, "method not allowed")
	}
	if r.URL.Path == "/healthz" {
		return 200, jsonBytes(map[string]string{"status": "ok", "service": "isme-metadata", "mode": s.mode}), "BYPASS"
	}
	if r.URL.Path == "/readyz" {
		ctx, cancel := context.WithTimeout(r.Context(), time.Second)
		defer cancel()
		if s.db.PingContext(ctx) != nil {
			return failure(503, "database unavailable")
		}
		return 200, jsonBytes(map[string]string{"status": "ready", "mode": s.mode}), "BYPASS"
	}
	if r.URL.Path == "/v1/catalog/regions" {
		return 200, jsonBytes(map[string]any{"schema": 1, "regions": regions}), "BYPASS"
	}
	a, e := parse(r)
	if e != nil {
		return failure(400, e.Error())
	}
	select {
	case s.requests <- struct{}{}:
		defer func() { <-s.requests }()
	default:
		return failure(503, "service busy")
	}
	key := strings.Join([]string{"v3", s.mode, a.kind, a.region, a.id, a.season, a.page, a.q}, ":")
	if a.kind != "search" {
		if b, expires, _, e := s.cached(key); e == nil && expires > time.Now().Unix() {
			return 200, b, "HIT"
		}
	}
	ch := s.flights.DoChan(key, func() (any, error) {
		// Bound background refreshes even after a requesting client disconnects.
		select {
		case s.fills <- struct{}{}:
			defer func() { <-s.fills }()
		default:
			return nil, errBusy
		}
		ctx, cancel := context.WithTimeout(context.Background(), 18*time.Second)
		defer cancel()
		if a.kind != "search" {
			if b, expires, _, e := s.cached(key); e == nil && expires > time.Now().Unix() {
				return result{b, "HIT"}, nil
			}
		}
		data, e := s.fetch(ctx, a)
		if e != nil {
			if a.kind != "search" {
				if b, expires, _, err := s.cached(key); err == nil && time.Now().Unix()-expires < 86400 {
					return result{b, "STALE"}, nil
				}
			}
			return nil, e
		}
		b := jsonBytes(map[string]any{"schema": 1, "mode": s.mode, "data": data})
		if len(b) > maxBody {
			return nil, errors.New("response too large")
		}
		if a.kind != "search" {
			if e := s.store(key, b, a.ttl); e != nil {
				return nil, e
			}
		}
		return result{b, "MISS"}, nil
	})
	select {
	case <-r.Context().Done():
		return failure(503, "request cancelled")
	case v := <-ch:
		if v.Err != nil {
			return failure(503, "metadata temporarily unavailable")
		}
		out := v.Val.(result)
		return 200, out.body, out.cache
	}
}

type result struct {
	body  []byte
	cache string
}

func (s *Service) cached(key string) (b []byte, expires, saved int64, e error) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	e = s.db.QueryRowContext(ctx, "SELECT body,expires,saved FROM cache WHERE key=?", key).Scan(&b, &expires, &saved)
	return
}
func (s *Service) store(key string, b []byte, ttl time.Duration) error {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	tx, e := s.db.BeginTx(ctx, nil)
	if e != nil {
		return e
	}
	defer tx.Rollback()
	now := time.Now()
	// At most 400 entries of <=256 KiB; expired data retained at most one day beyond TTL.
	if _, e = tx.ExecContext(ctx, "DELETE FROM cache WHERE expires < ?", now.Add(-24*time.Hour).Unix()); e != nil {
		return e
	}
	if _, e = tx.ExecContext(ctx, "DELETE FROM cache WHERE key IN (SELECT key FROM cache ORDER BY saved DESC,key LIMIT -1 OFFSET 399)"); e != nil {
		return e
	}
	if _, e = tx.ExecContext(ctx, "INSERT INTO cache(key,body,expires,saved) VALUES(?,?,?,?) ON CONFLICT(key) DO UPDATE SET body=excluded.body,expires=excluded.expires,saved=excluded.saved", key, b, now.Add(ttl).Unix(), now.Unix()); e != nil {
		return e
	}
	return tx.Commit()
}
func (s *Service) upstream(ctx context.Context, path string, q url.Values) (map[string]any, error) {
	if s.mode == "fixture" {
		return fixture(path, q), nil
	}
	s.mu.Lock()
	blocked := time.Now().Before(s.blockedUntil)
	s.mu.Unlock()
	if blocked {
		return nil, errBusy
	}
	select {
	case s.sem <- struct{}{}:
		defer func() { <-s.sem }()
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	if e := s.rate.Wait(ctx); e != nil {
		return nil, e
	}
	s.mu.Lock()
	blocked = time.Now().Before(s.blockedUntil)
	s.mu.Unlock()
	if blocked {
		return nil, errBusy
	}
	q.Set("language", "en-US")
	r, e := http.NewRequestWithContext(ctx, "GET", s.base+path+"?"+q.Encode(), nil)
	if e != nil {
		return nil, e
	}
	r.Header.Set("Authorization", "Bearer "+s.token)
	r.Header.Set("Accept", "application/json")
	resp, e := s.client.Do(r)
	if e != nil {
		return nil, errBusy
	}
	defer resp.Body.Close()
	if resp.StatusCode == 429 {
		until := time.Now().Add(time.Minute)
		if n, e := strconv.Atoi(resp.Header.Get("Retry-After")); e == nil && n > 0 && n < 86400 {
			until = time.Now().Add(time.Duration(n) * time.Second)
		} else if t, e := http.ParseTime(resp.Header.Get("Retry-After")); e == nil && t.After(time.Now()) {
			until = t
		}
		s.mu.Lock()
		if until.After(s.blockedUntil) {
			s.blockedUntil = until
		}
		s.mu.Unlock()
	}
	if resp.StatusCode != 200 {
		return nil, errBusy
	}
	b, e := io.ReadAll(io.LimitReader(resp.Body, 2*1024*1024+1))
	if e != nil || len(b) > 2*1024*1024 {
		return nil, errBusy
	}
	var obj map[string]any
	if json.Unmarshal(b, &obj) != nil || obj == nil {
		return nil, errBusy
	}
	return obj, nil
}

var fields = []string{"id", "title", "name", "original_title", "original_name", "original_language", "origin_country", "overview", "poster_path", "backdrop_path", "release_date", "first_air_date", "air_date", "runtime", "episode_run_time", "vote_average", "genre_ids", "genres", "status", "number_of_seasons", "number_of_episodes", "season_number", "episode_number", "still_path", "imdb_id"}

func item(m map[string]any, kind string) map[string]any {
	out := map[string]any{}
	for _, k := range fields {
		if v, ok := m[k]; ok {
			out[k] = v
		}
	}
	if kind == "" {
		kind, _ = m["media_type"].(string)
	}
	if kind != "movie" && kind != "tv" && kind != "episode" && kind != "season" {
		return nil
	}
	id, ok := m["id"].(float64)
	if !ok || id < 1 || id > 2147483647 || id != float64(int64(id)) {
		return nil
	}
	out["media_type"] = kind
	return out
}
func list(m map[string]any, kind, key string) ([]map[string]any, error) {
	arr, ok := m[key].([]any)
	if !ok {
		return nil, errBusy
	}
	out := []map[string]any{}
	for _, v := range arr {
		if obj, ok := v.(map[string]any); ok {
			if t := item(obj, kind); t != nil {
				out = append(out, t)
			}
		}
	}
	return out, nil
}
func (s *Service) fetch(ctx context.Context, a request) (any, error) {
	empty := func() url.Values { return url.Values{} }
	switch a.kind {
	case "platforms", "platform", "availability":
		return s.fetchPlatform(ctx, a)
	case "home":
		type row struct {
			Key   string           `json:"key"`
			Label string           `json:"label"`
			Items []map[string]any `json:"items"`
		}
		rows := []row{}
		specs := []struct {
			key, label, path, kind string
			q                      url.Values
		}{
			{"trending", "Trending worldwide", "/trending/all/day", "", empty()},
			{"weekly_movies", "Top 10 movies this week", "/trending/movie/week", "movie", empty()},
			{"weekly_tv", "Top 10 TV shows this week", "/trending/tv/week", "tv", empty()},
			{"popular_movies", "Popular movies", "/movie/popular", "movie", empty()},
			{"popular_tv", "Popular TV", "/tv/popular", "tv", empty()},
			{"new_releases", "Recently released movies", "/discover/movie", "movie", url.Values{
				"primary_release_date.gte": {time.Now().UTC().AddDate(0, 0, -90).Format("2006-01-02")},
				"primary_release_date.lte": {time.Now().UTC().Format("2006-01-02")},
				"sort_by":                  {"primary_release_date.desc"}, "include_adult": {"false"},
			}},
		}
		if a.region != "GLOBAL" {
			specs = append(specs, struct {
				key, label, path, kind string
				q                      url.Values
			}{"regional_movies", "Movies by country of origin", "/discover/movie", "movie", url.Values{"with_origin_country": {a.region}, "sort_by": {"popularity.desc"}}}, struct {
				key, label, path, kind string
				q                      url.Values
			}{"regional_tv", "TV by country of origin", "/discover/tv", "tv", url.Values{"with_origin_country": {a.region}, "sort_by": {"popularity.desc"}}})
		}
		for _, sp := range specs {
			m, e := s.upstream(ctx, sp.path, sp.q)
			if e != nil {
				return nil, e
			}
			l, e := list(m, sp.kind, "results")
			if e != nil {
				return nil, e
			}
			limit := 20
			if strings.HasPrefix(sp.key, "weekly_") {
				limit = 10
			}
			seen := map[string]bool{}
			distinct := make([]map[string]any, 0, limit)
			for _, title := range l {
				key := title["media_type"].(string) + ":" + strconv.FormatFloat(title["id"].(float64), 'f', 0, 64)
				if seen[key] {
					continue
				}
				seen[key] = true
				distinct = append(distinct, title)
				if len(distinct) == limit {
					break
				}
			}
			label := sp.label
			if strings.HasPrefix(sp.key, "weekly_") && len(distinct) < 10 {
				if sp.kind == "movie" {
					label = "Weekly trending movies"
				} else {
					label = "Weekly trending TV"
				}
			}
			rows = append(rows, row{sp.key, label, distinct})
		}
		return map[string]any{"region": a.region, "rows": rows}, nil
	case "search":
		m, e := s.upstream(ctx, "/search/multi", url.Values{"query": {a.q}, "page": {a.page}, "include_adult": {"false"}})
		if e != nil {
			return nil, e
		}
		l, e := list(m, "", "results")
		return map[string]any{"items": l, "page": m["page"], "total_pages": m["total_pages"]}, e
	case "genres":
		out := map[string]any{}
		for _, k := range []string{"movie", "tv"} {
			m, e := s.upstream(ctx, "/genre/"+k+"/list", empty())
			if e != nil {
				return nil, e
			}
			if g, ok := m["genres"].([]any); ok {
				out[k] = g
			} else {
				return nil, errBusy
			}
		}
		return out, nil
	default:
		k := "movie"
		path := "/movie/" + a.id
		if a.kind != "movies" {
			k = "tv"
			path = "/tv/" + a.id
		}
		if a.kind == "season" {
			k = "season"
			path += "/season/" + a.season
		}
		q := empty()
		if a.kind == "tv" {
			q.Set("append_to_response", "external_ids")
		}
		m, e := s.upstream(ctx, path, q)
		if e != nil {
			return nil, e
		}
		if a.kind == "tv" {
			if ids, ok := m["external_ids"].(map[string]any); ok {
				m["imdb_id"] = ids["imdb_id"]
			}
		}
		v := item(m, k)
		if v == nil {
			return nil, errBusy
		}
		if a.kind == "season" {
			n, e := strconv.Atoi(a.season)
			if e != nil || m["season_number"] != float64(n) {
				return nil, errBusy
			}
			l, e := list(m, "episode", "episodes")
			if e != nil {
				return nil, e
			}
			v["episodes"] = l
			v["series_id"], _ = strconv.Atoi(a.id)
		} else {
			n, _ := strconv.Atoi(a.id)
			if m["id"] != float64(n) {
				return nil, errBusy
			}
		}
		return v, nil
	}
}
func fixture(path string, q url.Values) map[string]any {
	m := func(id float64, k string) map[string]any {
		return map[string]any{"id": id, "name": "Synthetic series", "title": "Synthetic movie", "media_type": k, "overview": "Development fixture only", "origin_country": []string{q.Get("with_origin_country")}, "poster_path": nil}
	}
	if strings.HasPrefix(path, "/watch/providers/") {
		return map[string]any{"results": []any{map[string]any{"provider_id": float64(8), "provider_name": "Netflix", "logo_path": "/fixture.png"}}}
	}
	if strings.HasSuffix(path, "/watch/providers") {
		p := strings.Split(path, "/")
		id, _ := strconv.Atoi(p[2])
		return map[string]any{"id": float64(id), "results": map[string]any{"JP": map[string]any{"flatrate": []any{map[string]any{"provider_name": "Netflix"}}}}}
	}
	if strings.HasPrefix(path, "/genre/") {
		return map[string]any{"genres": []any{map[string]any{"id": 1, "name": "Fixture"}}}
	}
	if strings.Contains(path, "/season/") {
		p := strings.Split(path, "/")
		n, _ := strconv.Atoi(p[len(p)-1])
		e := m(901, "episode")
		e["episode_number"] = 1
		e["season_number"] = float64(n)
		v := m(900, "season")
		v["season_number"] = float64(n)
		v["episodes"] = []any{e}
		return v
	}
	if strings.HasPrefix(path, "/movie/") || strings.HasPrefix(path, "/tv/") {
		p := strings.Split(path, "/")
		if n, e := strconv.Atoi(p[len(p)-1]); e == nil {
			return m(float64(n), p[1])
		}
	}
	k := "movie"
	if strings.Contains(path, "/tv") {
		k = "tv"
	}
	return map[string]any{"results": []any{m(101, k)}, "page": 1, "total_pages": 1}
}
