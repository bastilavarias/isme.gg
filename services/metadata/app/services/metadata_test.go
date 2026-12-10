package services

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestMockUpstreamAndCache(t *testing.T) {
	var calls atomic.Int64
	var fail atomic.Bool
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		if r.Header.Get("Authorization") != "Bearer fixture-token" || r.URL.Query().Get("language") != "en-US" {
			t.Error("unexpected request contract")
		}
		if fail.Load() {
			w.Header().Set("Retry-After", "60")
			w.WriteHeader(429)
			return
		}
		time.Sleep(40 * time.Millisecond)
		fmt.Fprint(w, `{"id":123,"title":"Synthetic title","runtime":100}`)
	}))
	defer upstream.Close()
	db := filepath.Join(t.TempDir(), "cache.db")
	s, e := Open(db, "fixture-token", "live")
	if e != nil {
		t.Fatal(e)
	}
	s.base = upstream.URL
	var wg sync.WaitGroup
	for i := 0; i < 16; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			code, _, _ := s.Handle(httptest.NewRequest("GET", "/v1/movies/123", nil))
			if code != 200 {
				t.Errorf("coalesced response %d", code)
			}
		}()
	}
	wg.Wait()
	if n := calls.Load(); n != 1 {
		t.Fatalf("expected 1 upstream call, got %d", n)
	}
	s.Close()
	s, e = Open(db, "fixture-token", "live")
	if e != nil {
		t.Fatal(e)
	}
	defer s.Close()
	s.base = upstream.URL
	if code, _, cache := s.Handle(httptest.NewRequest("GET", "/v1/movies/123", nil)); code != 200 || cache != "HIT" {
		t.Fatalf("persistent cache %d %s", code, cache)
	}
	if _, e = s.db.Exec("UPDATE cache SET expires=?", time.Now().Add(-time.Second).Unix()); e != nil {
		t.Fatal(e)
	}
	fail.Store(true)
	if code, _, cache := s.Handle(httptest.NewRequest("GET", "/v1/movies/123", nil)); code != 200 || cache != "STALE" {
		t.Fatalf("stale cache %d %s", code, cache)
	}
	if code, _, _ := s.Handle(httptest.NewRequest("GET", "/v1/movies/124", nil)); code != 503 {
		t.Fatalf("rate-limit failure %d", code)
	}
	if n := calls.Load(); n != 2 {
		t.Fatalf("backoff failed, calls=%d", n)
	}
}
func TestRejectMismatchedDetails(t *testing.T) {
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, `{"id":456,"title":"Synthetic mismatch"}`) }))
	defer upstream.Close()
	s, e := Open(filepath.Join(t.TempDir(), "cache.db"), "fixture-token", "live")
	if e != nil {
		t.Fatal(e)
	}
	defer s.Close()
	s.base = upstream.URL
	if code, _, _ := s.Handle(httptest.NewRequest("GET", "/v1/movies/123", nil)); code != 503 {
		t.Fatalf("accepted conflicting ID: %d", code)
	}
	var count int
	if e := s.db.QueryRow("SELECT COUNT(*) FROM cache").Scan(&count); e != nil || count != 0 {
		t.Fatalf("cached conflicting ID: %d %v", count, e)
	}
}
