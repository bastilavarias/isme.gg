package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestBundledSourceRulesFileIsValid(t *testing.T) {
	raw, err := os.ReadFile("source-rules.json")
	if err != nil {
		t.Fatalf("read bundled source-rules.json: %v", err)
	}
	rules, err := parseAndValidateSourceRules(raw)
	if err != nil {
		t.Fatalf("validate bundled source-rules.json: %v", err)
	}
	if rules.Schema != 1 {
		t.Fatalf("expected schema 1, got %d", rules.Schema)
	}
	tr, ok := rules.Titles["tt21357150"]
	if !ok {
		t.Fatalf("expected tt21357150 rule in bundled source-rules.json")
	}
	if len(tr.Prefer) < 1 || len(tr.Prefer[0].AllTokens) == 0 {
		t.Fatalf("expected prefer rule for tt21357150, got %+v", tr)
	}
}

func TestSourceRulesEndpointETagHotReloadAndInvalidFallback(t *testing.T) {
	dir := t.TempDir()
	rulesFile := filepath.Join(dir, "source-rules.json")

	initial := `{
		"schema": 1,
		"updatedAt": "2027-01-02T05:00:00Z",
		"ttlSeconds": 900,
		"global": {
			"boostTokens": ["DCRip", "WEB-DL"],
			"blockTokens": ["CAM"]
		},
		"titles": {
			"tt21357150": {
				"matchTitle": "Avengers Doomsday",
				"prefer": [{"allTokens": ["PLSUB.AI", "DCRip", "HEVC-AdL"]}],
				"blockHashes": ["0123456789ABCDEF0123456789abcdef01234567"]
			}
		}
	}`
	if err := os.WriteFile(rulesFile, []byte(initial), 0o600); err != nil {
		t.Fatalf("write initial rules: %v", err)
	}

	cache, err := OpenCache(":memory:")
	if err != nil {
		t.Fatalf("open cache: %v", err)
	}
	defer cache.Close()

	svc := NewService(cache, nil, nil, 2*time.Second)
	store := NewRulesStore(rulesFile, 10*time.Millisecond)
	svc.SetRulesStore(store)
	handler := svc.Routes()

	// 1. Initial GET -> 200 OK with ETag and Cache-Control
	req := httptest.NewRequest(http.MethodGet, "/v1/source-rules", nil)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
	}
	etag1 := rec.Header().Get("ETag")
	if !strings.HasPrefix(etag1, `"`) || !strings.HasSuffix(etag1, `"`) {
		t.Fatalf("expected quoted strong ETag, got %q", etag1)
	}
	if !strings.Contains(rec.Header().Get("Cache-Control"), "max-age=300") {
		t.Fatalf("unexpected Cache-Control: %q", rec.Header().Get("Cache-Control"))
	}
	if rec.Header().Get("X-Rules-Schema") != "1" {
		t.Fatalf("unexpected X-Rules-Schema: %q", rec.Header().Get("X-Rules-Schema"))
	}

	var decoded SourceRules
	if err := json.Unmarshal(rec.Body.Bytes(), &decoded); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if decoded.Titles["tt21357150"].BlockHashes[0] != "0123456789abcdef0123456789abcdef01234567" {
		t.Fatalf("expected lowercase normalized hash, got %+v", decoded.Titles["tt21357150"].BlockHashes)
	}

	// 2. If-None-Match exact & weak -> 304 Not Modified
	for _, header := range []string{etag1, "W/" + etag1, `"other", ` + etag1, "*"} {
		req304 := httptest.NewRequest(http.MethodGet, "/v1/source-rules", nil)
		req304.Header.Set("If-None-Match", header)
		rec304 := httptest.NewRecorder()
		handler.ServeHTTP(rec304, req304)
		if rec304.Code != http.StatusNotModified {
			t.Fatalf("If-None-Match=%q: expected 304, got %d", header, rec304.Code)
		}
		if rec304.Body.Len() != 0 {
			t.Fatalf("expected empty 304 body, got %d bytes", rec304.Body.Len())
		}
	}

	// 3. Hot-reload valid update -> new ETag and updated payload
	time.Sleep(25 * time.Millisecond)
	updated := `{
		"schema": 1,
		"updatedAt": "2027-01-02T06:00:00Z",
		"ttlSeconds": 600,
		"global": {"boostTokens": ["bluray"]},
		"titles": {
			"tt21357150": {
				"matchTitle": "avengers doomsday",
				"prefer": [{"allTokens": ["dcprip", "rmteam"]}]
			}
		}
	}`
	if err := os.WriteFile(rulesFile, []byte(updated), 0o600); err != nil {
		t.Fatalf("write updated rules: %v", err)
	}
	// Bump mtime explicitly in case filesystem has coarse mtime granularity.
	future := time.Now().Add(2 * time.Second)
	_ = os.Chtimes(rulesFile, future, future)

	reqReload := httptest.NewRequest(http.MethodGet, "/v1/source-rules", nil)
	reqReload.Header.Set("If-None-Match", etag1)
	recReload := httptest.NewRecorder()
	handler.ServeHTTP(recReload, reqReload)
	if recReload.Code != http.StatusOK {
		t.Fatalf("expected 200 after hot reload with stale ETag, got %d", recReload.Code)
	}
	etag2 := recReload.Header().Get("ETag")
	if etag2 == etag1 {
		t.Fatalf("expected ETag to change after hot reload")
	}
	var decoded2 SourceRules
	if err := json.Unmarshal(recReload.Body.Bytes(), &decoded2); err != nil {
		t.Fatalf("decode updated response: %v", err)
	}
	if decoded2.TTLSeconds != 600 || decoded2.Titles["tt21357150"].Prefer[0].AllTokens[0] != "dcprip" {
		t.Fatalf("unexpected reloaded rules: %+v", decoded2)
	}

	// 4. Malformed JSON update -> keeps serving last valid ruleset (etag2)
	time.Sleep(25 * time.Millisecond)
	if err := os.WriteFile(rulesFile, []byte(`{"schema": 1, broken json`), 0o600); err != nil {
		t.Fatalf("write broken rules: %v", err)
	}
	future2 := future.Add(2 * time.Second)
	_ = os.Chtimes(rulesFile, future2, future2)

	reqBroken := httptest.NewRequest(http.MethodGet, "/v1/source-rules", nil)
	recBroken := httptest.NewRecorder()
	handler.ServeHTTP(recBroken, reqBroken)
	if recBroken.Code != http.StatusOK {
		t.Fatalf("expected 200 serving last valid ruleset, got %d", recBroken.Code)
	}
	if recBroken.Header().Get("ETag") != etag2 {
		t.Fatalf("expected last valid ETag %q to be preserved, got %q", etag2, recBroken.Header().Get("ETag"))
	}
}

func TestSourceRulesValidationRejectsBadInputs(t *testing.T) {
	cases := []struct {
		name string
		raw  string
	}{
		{"wrong schema", `{"schema":2,"ttlSeconds":900,"titles":{}}`},
		{"ttl too low", `{"schema":1,"ttlSeconds":10,"titles":{}}`},
		{"invalid imdb key", `{"schema":1,"ttlSeconds":900,"titles":{"bad_id":{}}}`},
		{"invalid block hash", `{"schema":1,"ttlSeconds":900,"titles":{"tt21357150":{"blockHashes":["not-a-hash"]}}}`},
		{"empty prefer rule", `{"schema":1,"ttlSeconds":900,"titles":{"tt21357150":{"prefer":[{}]}}}`},
		{"invalid updatedAt", `{"schema":1,"updatedAt":"yesterday","ttlSeconds":900,"titles":{}}`},
	}
	for _, tc := range cases {
		if _, err := parseAndValidateSourceRules([]byte(tc.raw)); err == nil {
			t.Errorf("%s: expected validation error, got nil", tc.name)
		}
	}
}

func TestMissingRulesFileFallsBackToDefaults(t *testing.T) {
	store := NewRulesStore(filepath.Join(t.TempDir(), "does-not-exist.json"), 10*time.Millisecond)
	snap := store.Snapshot()
	if snap.rules.Schema != 1 || snap.rules.TTLSeconds != defaultRulesTTLSeconds {
		t.Fatalf("unexpected default rules: %+v", snap.rules)
	}
	if snap.etag == "" {
		t.Fatalf("expected non-empty default ETag")
	}
}
