package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"sync"
	"syscall"
	"time"
)

const (
	sessionTTL  = 90 * time.Second
	maxSessions = 20000
)

var sessionID = regexp.MustCompile("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$")

type presence struct {
	mu       sync.Mutex
	sessions map[string]time.Time
	now      func() time.Time
}

func newPresence(now func() time.Time) *presence {
	return &presence{sessions: make(map[string]time.Time), now: now}
}

func (p *presence) prune(now time.Time) {
	for id, seen := range p.sessions {
		if now.Sub(seen) >= sessionTTL {
			delete(p.sessions, id)
		}
	}
}

func (p *presence) cleanup(ctx context.Context) {
	ticker := time.NewTicker(30 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			p.mu.Lock()
			p.prune(p.now())
			p.mu.Unlock()
		}
	}
}

func (p *presence) handle(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Type", "application/json")
	if r.Method != http.MethodPost && r.Method != http.MethodDelete {
		w.Header().Set("Allow", "POST, DELETE")
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, 256)
	var req struct {
		SessionID string `json:"session_id"`
	}
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if dec.Decode(&req) != nil || dec.Decode(new(any)) != io.EOF || !sessionID.MatchString(req.SessionID) {
		w.WriteHeader(http.StatusBadRequest)
		return
	}
	// UUIDs are case-insensitive. Normalize without storing other request data.
	id := req.SessionID
	normalized := []byte(id)
	for i, b := range normalized {
		if b >= 'A' && b <= 'F' {
			normalized[i] = b + ('a' - 'A')
		}
	}
	id = string(normalized)
	p.mu.Lock()
	now := p.now()
	p.prune(now)
	if r.Method == http.MethodDelete {
		delete(p.sessions, id)
	} else {
		if _, exists := p.sessions[id]; !exists && len(p.sessions) >= maxSessions {
			p.mu.Unlock()
			w.WriteHeader(http.StatusServiceUnavailable)
			return
		}
		p.sessions[id] = now
	}
	count := len(p.sessions)
	p.mu.Unlock()
	_ = json.NewEncoder(w).Encode(struct {
		Online int `json:"online"`
	}{count})
}

func (p *presence) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/presence", p.handle)
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok\n"))
	})
	return mux
}

func main() {
	if len(os.Args) == 2 && os.Args[1] == "healthcheck" {
		client := http.Client{Timeout: 2 * time.Second}
		res, err := client.Get("http://127.0.0.1:8080/healthz")
		if err != nil {
			os.Exit(1)
		}
		_ = res.Body.Close()
		if res.StatusCode != http.StatusOK {
			os.Exit(1)
		}
		return
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	p := newPresence(time.Now)
	go p.cleanup(ctx)
	server := &http.Server{
		Addr:              ":8080",
		Handler:           p.routes(),
		ReadHeaderTimeout: 3 * time.Second,
		ReadTimeout:       5 * time.Second,
		WriteTimeout:      5 * time.Second,
		IdleTimeout:       30 * time.Second,
		MaxHeaderBytes:    8192,
	}
	go func() {
		<-ctx.Done()
		shutdown, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = server.Shutdown(shutdown)
	}()
	log.Print("presence listening on :8080")
	if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatal(err)
	}
}
