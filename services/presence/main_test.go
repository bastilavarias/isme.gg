package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"
)

const firstID = "550e8400-e29b-41d4-a716-446655440000"
const secondID = "550e8400-e29b-41d4-a716-446655440001"

func request(h http.Handler, method, body string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	h.ServeHTTP(w, httptest.NewRequest(method, "/presence", strings.NewReader(body)))
	return w
}

func heartbeat(t *testing.T, h http.Handler, method, id string, want int) {
	t.Helper()
	w := request(h, method, fmt.Sprintf(`{"session_id":%q}`, id))
	var body struct{ Online int }
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &body) != nil || body.Online != want {
		t.Fatalf("want %d, got status %d body %s", want, w.Code, w.Body)
	}
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("missing no-store")
	}
}

func TestLifecycle(t *testing.T) {
	now := time.Unix(0, 0)
	h := newPresence(func() time.Time { return now }).routes()
	heartbeat(t, h, "POST", firstID, 1)
	heartbeat(t, h, "POST", strings.ToUpper(firstID), 1)
	heartbeat(t, h, "POST", secondID, 2)
	now = now.Add(30 * time.Second)
	heartbeat(t, h, "POST", secondID, 2)
	now = now.Add(60 * time.Second)
	heartbeat(t, h, "POST", secondID, 1)
	heartbeat(t, h, "DELETE", firstID, 1)
	heartbeat(t, h, "DELETE", secondID, 0)
	heartbeat(t, h, "DELETE", secondID, 0)
	heartbeat(t, h, "POST", secondID, 1)
}

func TestInvalidRequests(t *testing.T) {
	h := newPresence(time.Now).routes()
	for _, body := range []string{"", "null", "{}", `{"session_id":"serial"}`, `{"session_id":"` + firstID + `","device":"phone"}`, `{"session_id":"` + firstID + `"}{}`, strings.Repeat(" ", 300)} {
		if w := request(h, "POST", body); w.Code != 400 {
			t.Errorf("expected 400, got %d for %q", w.Code, body)
		}
	}
	if w := request(h, "GET", ""); w.Code != 405 {
		t.Errorf("expected 405, got %d", w.Code)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, httptest.NewRequest("GET", "/healthz", nil))
	if w.Code != 200 {
		t.Fatalf("health status %d", w.Code)
	}
	heartbeat(t, h, "POST", firstID, 1)
}

func TestConcurrentHeartbeats(t *testing.T) {
	h := newPresence(time.Now).routes()
	var wg sync.WaitGroup
	for i := 0; i < 100; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			id := fmt.Sprintf("550e8400-e29b-41d4-a716-%012x", i)
			if w := request(h, "POST", fmt.Sprintf(`{"session_id":%q}`, id)); w.Code != 200 {
				t.Errorf("heartbeat status %d", w.Code)
			}
		}(i)
	}
	wg.Wait()
	heartbeat(t, h, "POST", "550e8400-e29b-41d4-a716-000000000000", 100)
}

func TestCapacity(t *testing.T) {
	now := time.Unix(0, 0)
	p := newPresence(func() time.Time { return now })
	for i := 0; i < maxSessions; i++ {
		p.sessions[fmt.Sprintf("550e8400-e29b-41d4-a716-%012x", i)] = now
	}
	h := p.routes()
	if w := request(h, "POST", fmt.Sprintf(`{"session_id":%q}`, firstID)); w.Code != 503 {
		t.Fatalf("expected 503, got %d", w.Code)
	}
	heartbeat(t, h, "POST", "550e8400-e29b-41d4-a716-000000000000", maxSessions)
	now = now.Add(sessionTTL)
	heartbeat(t, h, "POST", firstID, 1)
}
