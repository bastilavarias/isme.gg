package services

import (
	"context"
	"encoding/json"
	"errors"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"time"
)

// The provider directory is the authority for country and media type. Only
// brands shown by the client are admitted to avoid unbounded query variants.
var platformAliases = map[string][]string{
	"netflix":     {"netflix", "netflix standard with ads", "netflix basic with ads"},
	"disney":      {"disney plus", "disney+"},
	"prime":       {"amazon prime video", "amazon prime video with ads", "prime video"},
	"max":         {"max", "hbo max", "max with ads", "hbo max with ads"},
	"apple":       {"apple tv", "apple tv plus", "apple tv+"},
	"crunchyroll": {"crunchyroll"}, "hulu": {"hulu"},
	"paramount": {"paramount plus", "paramount+", "paramount plus essential", "paramount plus premium", "paramount plus with showtime"},
	"peacock":   {"peacock", "peacock premium", "peacock premium plus"},
	"iwant":     {"iwant", "iwanttfc", "iwant tfc"}, "viu": {"viu", "viu premium"}, "iqiyi": {"iqiyi"},
}

func platformBrand(name string) string {
	name = strings.ToLower(strings.TrimSpace(name))
	for brand, aliases := range platformAliases {
		for _, alias := range aliases {
			if name == alias {
				return brand
			}
		}
	}
	return ""
}
func parsePlatform(path string, q url.Values, a *request, allowed map[string]bool) error {
	a.region = q.Get("region")
	allowed["region"] = true
	valid := false
	for _, r := range append(append([]string{}, regions...), "SG", "AU", "CA") {
		if r == a.region {
			valid = true
		}
	}
	if !valid || (a.region == "GLOBAL" && path != "/v1/platforms") {
		return errors.New("invalid availability region")
	}
	a.ttl = 12 * time.Hour
	if path == "/v1/platforms" {
		a.kind = "platforms"
		a.ttl = 24 * time.Hour
		return nil
	}
	allowed["kind"] = true
	a.season = q.Get("kind")
	if a.season != "movie" && a.season != "tv" {
		return errors.New("invalid media kind")
	}
	if path == "/v1/platform/availability" {
		a.kind = "availability"
		allowed["id"] = true
		a.id = q.Get("id")
		if !validID(a.id) {
			return errors.New("invalid title ID")
		}
		return nil
	}
	a.kind = "platform"
	allowed["platform"] = true
	allowed["row"] = true
	a.id = q.Get("platform")
	if _, ok := platformAliases[a.id]; !ok {
		return errors.New("unsupported platform")
	}
	a.q = q.Get("row")
	if a.q == "" {
		a.q = "popular"
	}
	switch a.q {
	case "popular", "recent", "rated":
	case "anime":
		if a.season != "tv" || a.id != "crunchyroll" {
			return errors.New("invalid anime collection")
		}
	default:
		return errors.New("invalid platform row")
	}
	return nil
}

type provider struct {
	ID    int    `json:"id"`
	Name  string `json:"name"`
	Logo  string `json:"logo"`
	Movie bool   `json:"movie"`
	TV    bool   `json:"tv"`
}
type platformDirectory struct {
	Region    string     `json:"region"`
	Providers []provider `json:"providers"`
}

func providerID(v any) int {
	f, ok := v.(float64)
	if !ok || f < 1 || f > 99999999 || f != float64(int(f)) {
		return 0
	}
	return int(f)
}
func (s *Service) directory(ctx context.Context, region string) (platformDirectory, error) {
	// Shared cache across all platform shelves for this region, including
	// concurrent cold fills. No per-shelf provider-directory fan-out.
	key := "provider-directory-v1:" + s.mode + ":" + region
	decode := func(b []byte) (platformDirectory, error) {
		var d platformDirectory
		e := json.Unmarshal(b, &d)
		return d, e
	}
	if b, expiry, _, e := s.cached(key); e == nil && expiry > time.Now().Unix() {
		return decode(b)
	}
	resultCh := s.flights.DoChan(key, func() (any, error) {
		if b, expiry, _, e := s.cached(key); e == nil && expiry > time.Now().Unix() {
			return decode(b)
		}
		d := platformDirectory{Region: region, Providers: []provider{}}
		providers := map[int]provider{}
		for _, kind := range []string{"movie", "tv"} {
			q := url.Values{}
			if region != "GLOBAL" {
				q.Set("watch_region", region)
			}
			m, e := s.upstream(ctx, "/watch/providers/"+kind, q)
			if e != nil {
				return d, e
			}
			rows, ok := m["results"].([]any)
			if !ok {
				return d, errBusy
			}
			for _, raw := range rows {
				row, ok := raw.(map[string]any)
				if !ok {
					continue
				}
				id := providerID(row["provider_id"])
				name, _ := row["provider_name"].(string)
				if id == 0 || platformBrand(name) == "" {
					continue
				}
				p := providers[id]
				p.ID = id
				p.Name = name
				p.Logo, _ = row["logo_path"].(string)
				if region != "GLOBAL" {
					if kind == "movie" {
						p.Movie = true
					} else {
						p.TV = true
					}
				}
				providers[id] = p
			}
		}
		for _, p := range providers {
			d.Providers = append(d.Providers, p)
		}
		sort.Slice(d.Providers, func(i, j int) bool { return d.Providers[i].ID < d.Providers[j].ID })
		if e := s.store(key, jsonBytes(d), 24*time.Hour); e != nil {
			return d, e
		}
		return d, nil
	})
	select {
	case <-ctx.Done():
		return platformDirectory{}, ctx.Err()
	case r := <-resultCh:
		if r.Err != nil {
			return platformDirectory{}, r.Err
		}
		return r.Val.(platformDirectory), nil
	}
}
func (s *Service) fetchPlatform(ctx context.Context, a request) (any, error) {
	if a.kind == "platforms" {
		return s.directory(ctx, a.region)
	}
	if a.kind == "availability" {
		m, e := s.upstream(ctx, "/"+a.season+"/"+a.id+"/watch/providers", url.Values{})
		if e != nil {
			return nil, e
		}
		id, _ := strconv.Atoi(a.id)
		if providerID(m["id"]) != id {
			return nil, errBusy
		}
		results, ok := m["results"].(map[string]any)
		if !ok {
			return nil, errBusy
		}
		brands := []string{}
		seen := map[string]bool{}
		if regional, ok := results[a.region].(map[string]any); ok {
			for _, monetization := range []string{"flatrate", "free", "ads"} {
				rows, _ := regional[monetization].([]any)
				for _, raw := range rows {
					if row, ok := raw.(map[string]any); ok {
						name, _ := row["provider_name"].(string)
						brand := platformBrand(name)
						if brand != "" && !seen[brand] {
							seen[brand] = true
							brands = append(brands, brand)
						}
					}
				}
			}
		}
		sort.Strings(brands)
		return map[string]any{"region": a.region, "kind": a.season, "id": id, "brands": brands}, nil
	}
	directory, e := s.directory(ctx, a.region)
	if e != nil {
		return nil, e
	}
	ids := []string{}
	for _, p := range directory.Providers {
		if platformBrand(p.Name) == a.id && ((a.season == "movie" && p.Movie) || (a.season == "tv" && p.TV)) {
			ids = append(ids, strconv.Itoa(p.ID))
		}
	}
	items := []map[string]any{}
	if len(ids) > 0 {
		date := time.Now().UTC().Format("2006-01-02")
		dateField := "primary_release_date"
		if a.season == "tv" {
			dateField = "first_air_date"
		}
		q := url.Values{"watch_region": {a.region}, "with_watch_providers": {strings.Join(ids, "|")}, "with_watch_monetization_types": {"flatrate|free|ads"}, "include_adult": {"false"}, "sort_by": {"popularity.desc"}, dateField + ".lte": {date}}
		switch a.q {
		case "recent":
			q.Set("sort_by", dateField+".desc")
		case "rated":
			q.Set("sort_by", "vote_average.desc")
			q.Set("vote_count.gte", "50")
		case "anime":
			q.Set("with_genres", "16")
			q.Set("with_origin_country", "JP")
		}
		m, e := s.upstream(ctx, "/discover/"+a.season, q)
		if e != nil {
			return nil, e
		}
		rows, e := list(m, a.season, "results")
		if e != nil {
			return nil, e
		}
		seen := map[int]bool{}
		for _, row := range rows {
			if id := providerID(row["id"]); id > 0 && !seen[id] {
				seen[id] = true
				items = append(items, row)
				if len(items) == 20 {
					break
				}
			}
		}
	}
	return map[string]any{"region": a.region, "platform": a.id, "kind": a.season, "row": a.q, "items": items}, nil
}
