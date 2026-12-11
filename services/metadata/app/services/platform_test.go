package services

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"sync/atomic"
	"testing"
)

func TestPlatformDirectoryAndCatalog(t *testing.T) {
	var directoryCalls, discoverCalls atomic.Int64
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		switch r.URL.Path {
		case "/watch/providers/movie", "/watch/providers/tv":
			directoryCalls.Add(1)
			if q.Get("watch_region") != "JP" {
				t.Errorf("wrong directory region: %s", q.Get("watch_region"))
			}
			fmt.Fprint(w, `{"results":[{"provider_id":8,"provider_name":"Netflix","logo_path":"/netflix.png"},{"provider_id":99,"provider_name":"Unrelated"},{"provider_id":511,"provider_name":"iWant"},{"provider_id":158,"provider_name":"Viu"}]}`)
		case "/discover/movie":
			discoverCalls.Add(1)
			if q.Get("watch_region") != "JP" || q.Get("with_watch_providers") != "8" || q.Get("with_watch_monetization_types") != "flatrate|free|ads" {
				t.Errorf("wrong discover filters: %v", q)
			}
			fmt.Fprint(w, `{"results":[{"id":123,"title":"Fixture title","release_date":"2024-01-01"},{"id":123,"title":"Duplicate"}]}`)
		case "/movie/123/watch/providers":
			fmt.Fprint(w, `{"id":123,"results":{"JP":{"rent":[{"provider_name":"Disney Plus"}],"flatrate":[{"provider_name":"Netflix"},{"provider_name":"iWant"},{"provider_name":"Viu Premium"}]},"PH":{"flatrate":[{"provider_name":"Disney Plus"}]}}}`)
		default:
			t.Errorf("unexpected upstream %s", r.URL.Path)
			w.WriteHeader(404)
		}
	}))
	defer upstream.Close()
	s, e := Open(filepath.Join(t.TempDir(), "db"), "fixture-token", "live")
	if e != nil {
		t.Fatal(e)
	}
	defer s.Close()
	s.base = upstream.URL
	check := func(path string) map[string]any {
		t.Helper()
		status, body, _ := s.Handle(httptest.NewRequest("GET", path, nil))
		if status != 200 {
			t.Fatalf("HTTP %d: %s", status, body)
		}
		var envelope struct{ Data map[string]any }
		if e := json.Unmarshal(body, &envelope); e != nil {
			t.Fatal(e)
		}
		return envelope.Data
	}
	directory := check("/v1/platforms?region=JP")
	if len(directory["providers"].([]any)) != 1 {
		t.Fatal("unknown provider admitted")
	}
	for _, row := range []string{"popular", "recent", "rated"} {
		d := check("/v1/catalog/platform?region=JP&platform=netflix&kind=movie&row=" + row)
		if len(d["items"].([]any)) != 1 {
			t.Fatal("duplicates not removed")
		}
	}
	empty := check("/v1/catalog/platform?region=JP&platform=disney&kind=movie")
	if len(empty["items"].([]any)) != 0 {
		t.Fatal("unavailable provider returned titles")
	}
	if directoryCalls.Load() != 2 || discoverCalls.Load() != 3 {
		t.Fatalf("unexpected fan-out %d/%d", directoryCalls.Load(), discoverCalls.Load())
	}
	brands := check("/v1/platform/availability?region=JP&kind=movie&id=123")["brands"].([]any)
	if len(brands) != 1 || brands[0] != "netflix" {
		t.Fatalf("wrong badges %v", brands)
	}
}
