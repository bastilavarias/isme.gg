package services

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
)

func TestHomeWeeklyAndRegionalContract(t *testing.T) {
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/discover/movie" && r.URL.Query().Get("with_origin_country") == "" {
			if r.URL.Query().Get("primary_release_date.lte") == "" || r.URL.Query().Get("primary_release_date.gte") == "" {
				t.Error("missing release date window")
			}
		}
		if strings.HasPrefix(r.URL.Path, "/discover/") && r.URL.Query().Get("with_origin_country") != "" && r.URL.Query().Get("with_origin_country") != "PH" {
			t.Error("incorrect country")
		}
		kind := "movie"
		if strings.Contains(r.URL.Path, "/tv") {
			kind = "tv"
		}
		var rows []map[string]any
		for i := 1; i <= 13; i++ {
			rows = append(rows, map[string]any{"id": i, "media_type": kind, "title": "Fixture movie", "name": "Fixture series"})
		}
		rows = append(rows, rows[0])
		json.NewEncoder(w).Encode(map[string]any{"results": rows})
	}))
	defer upstream.Close()
	s, err := Open(filepath.Join(t.TempDir(), "cache.db"), "fixture-token", "live")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	s.base = upstream.URL
	code, body, cache := s.Handle(httptest.NewRequest("GET", "/v1/catalog/home?region=PH", nil))
	if code != 200 || cache != "MISS" {
		t.Fatalf("unexpected result %d %s", code, cache)
	}
	var envelope struct {
		Data struct {
			Region string
			Rows   []struct {
				Key, Label string
				Items      []map[string]any
			}
		}
	}
	if err := json.Unmarshal(body, &envelope); err != nil {
		t.Fatal(err)
	}
	if envelope.Data.Region != "PH" {
		t.Fatal("region mismatch")
	}
	rows := map[string]int{}
	for _, row := range envelope.Data.Rows {
		rows[row.Key] = len(row.Items)
	}
	if len(rows) != 8 || rows["weekly_movies"] != 10 || rows["weekly_tv"] != 10 ||
		rows["regional_movies"] != 13 || rows["regional_tv"] != 13 || rows["new_releases"] != 13 {
		t.Fatalf("wrong shelves: %v", rows)
	}
}
