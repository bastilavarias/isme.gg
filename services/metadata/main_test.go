package main

import (
	"encoding/json"
	"isme.gg/metadata/app/services"
	"isme.gg/metadata/bootstrap"
	"net/http/httptest"
	"path/filepath"
	"testing"
)

func TestHTTPContract(t *testing.T) {
	s, err := services.Open(filepath.Join(t.TempDir(), "cache.db"), "", "fixture")
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	app := bootstrap.Boot(s)
	route := app.MakeRoute()
	if route == nil {
		t.Fatal("missing Goravel router")
	}
	for _, tt := range []struct {
		path  string
		code  int
		cache string
	}{
		{"/healthz", 200, "BYPASS"}, {"/readyz", 200, "BYPASS"},
		{"/v1/catalog/regions", 200, "BYPASS"},
		{"/v1/catalog/home?region=GLOBAL", 200, "MISS"},
		{"/v1/catalog/home?region=GLOBAL", 200, "HIT"},
		{"/v1/catalog/home?region=PH", 200, "MISS"},
		{"/v1/catalog/home?region=PH", 200, "HIT"},
		{"/v1/catalog/home?region=INVALID", 400, "BYPASS"},
		{"/v1/movies/550", 200, "MISS"}, {"/v1/tv/550", 200, "MISS"},
		{"/v1/tv/550/seasons/1", 200, "MISS"},
		{"/v1/genres", 200, "MISS"},
		{"/v1/platforms?region=JP", 200, "MISS"},
		{"/v1/platforms?region=JP", 200, "HIT"},
		{"/v1/platforms?region=GLOBAL", 200, "MISS"},
		{"/v1/catalog/platform?region=JP&platform=netflix&kind=movie&row=popular", 200, "MISS"},
		{"/v1/catalog/platform?region=JP&platform=netflix&kind=movie&row=popular", 200, "HIT"},
		{"/v1/catalog/platform?region=PH&platform=netflix&kind=movie&row=popular", 200, "MISS"},
		{"/v1/catalog/platform?region=JP&platform=netflix&kind=tv&row=rated", 200, "MISS"},
		{"/v1/platform/availability?region=JP&kind=movie&id=123", 200, "MISS"},
		{"/v1/catalog/platform?region=GLOBAL&platform=netflix&kind=movie", 400, "BYPASS"},
		{"/v1/catalog/platform?region=JP&platform=bogus&kind=movie", 400, "BYPASS"},
		{"/v1/catalog/platform?region=JP&platform=netflix&kind=movie&ids=123", 400, "BYPASS"},
		{"/v1/platform/availability?region=JP&kind=person&id=123", 400, "BYPASS"},
		{"/v1/search?q=test", 200, "MISS"}, {"/v1/search?q=test", 200, "MISS"},
		{"/v1/search?q=test&page=999", 400, "BYPASS"},
		{"/v1/catalog/home?region=PH&region=US", 400, "BYPASS"},
	} {
		r := httptest.NewRecorder()
		route.ServeHTTP(r, httptest.NewRequest("GET", tt.path, nil))
		if r.Code != tt.code || r.Header().Get("X-Metadata-Cache") != tt.cache || !json.Valid(r.Body.Bytes()) || r.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s: got %d cache %q body %.200s", tt.path, r.Code, r.Header().Get("X-Metadata-Cache"), r.Body.String())
		}
	}
}
