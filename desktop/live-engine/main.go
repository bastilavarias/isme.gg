package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const origin = "https://demo.unified-streaming.com/k8s/live/scte35.isml/"
const playlist = "scte35-audio_eng=128000-video=1000000.m3u8"
const maxSegment = 4 << 20
const maxCache = 32 << 20

var segmentName = regexp.MustCompile("^scte35-audio_eng=128000-video=1000000-[0-9]+\\.ts$")

type entry struct {
	data []byte
	at   time.Time
}
type cache struct {
	mu      sync.Mutex
	entries map[string]entry
	size    int
}

func (c *cache) get(name string) []byte {
	c.mu.Lock()
	defer c.mu.Unlock()
	e, ok := c.entries[name]
	if !ok {
		return nil
	}
	if time.Since(e.at) > 90*time.Second {
		delete(c.entries, name)
		c.size -= len(e.data)
		return nil
	}
	return e.data
}
func (c *cache) put(name string, data []byte) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if old, ok := c.entries[name]; ok {
		c.size -= len(old.data)
	}
	c.entries[name] = entry{data, time.Now()}
	c.size += len(data)
	for c.size > maxCache || len(c.entries) > 128 {
		var key string
		var earliest time.Time
		for k, e := range c.entries {
			if key == "" || e.at.Before(earliest) {
				key = k
				earliest = e.at
			}
		}
		c.size -= len(c.entries[key].data)
		delete(c.entries, key)
	}
}

type counters struct {
	origin atomic.Uint64
	peer   atomic.Uint64
	upload atomic.Uint64
	cache  atomic.Uint64
}
type lab struct {
	token        string
	upstream     func(context.Context, string, int64) ([]byte, error)
	cache        cache
	stats        counters
	mu           sync.Mutex
	signalMu     sync.Mutex
	loopbackOnly bool
	peer         *peer
	allowed      map[string]time.Time
}

func newLab(token string, fetch func(context.Context, string, int64) ([]byte, error)) *lab {
	return &lab{token: token, upstream: fetch, cache: cache{entries: map[string]entry{}}, allowed: map[string]time.Time{}}
}

var client = &http.Client{Timeout: 12 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return errors.New("redirect forbidden") }}

func fetch(ctx context.Context, name string, limit int64) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, origin+name, nil)
	if err != nil {
		return nil, err
	}
	res, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return nil, fmt.Errorf("upstream status %d", res.StatusCode)
	}
	b, err := io.ReadAll(io.LimitReader(res.Body, limit+1))
	if err != nil || int64(len(b)) > limit {
		return nil, errors.New("upstream size/read")
	}
	return b, nil
}
func validTS(b []byte) bool {
	if len(b) < 188 || len(b) > maxSegment || len(b)%188 != 0 {
		return false
	}
	for i := 0; i < len(b); i += 188 {
		if b[i] != 0x47 {
			return false
		}
	}
	return true
}
func (l *lab) refresh(ctx context.Context) ([]byte, error) {
	b, err := l.upstream(ctx, playlist, 256<<10)
	if err != nil {
		return nil, err
	}
	if !bytes.HasPrefix(b, []byte("#EXTM3U")) {
		return nil, errors.New("not HLS")
	}
	lines := strings.Split(string(b), "\n")
	names := map[string]time.Time{}
	for i, line := range lines {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		if strings.HasPrefix(line, "#") {
			// This fixed TS demo does not use external resources, encryption or byte ranges.
			if strings.Contains(line, "URI=") || strings.HasPrefix(line, "#EXT-X-BYTERANGE") {
				return nil, errors.New("unsupported playlist")
			}
			continue
		}
		if !segmentName.MatchString(line) {
			return nil, errors.New("unexpected media URI")
		}
		names[line] = time.Now().Add(90 * time.Second)
		lines[i] = line // relative to authenticated local playlist
	}
	if len(names) == 0 {
		return nil, errors.New("empty playlist")
	}
	l.mu.Lock()
	now := time.Now()
	for k, t := range l.allowed {
		if t.Before(now) {
			delete(l.allowed, k)
		}
	}
	for k, t := range names {
		l.allowed[k] = t
	}
	l.mu.Unlock()
	return []byte(strings.Join(lines, "\n")), nil
}
func (l *lab) media(ctx context.Context, name string) ([]byte, error) {
	l.mu.Lock()
	expiry := l.allowed[name]
	p := l.peer
	l.mu.Unlock()
	if time.Now().After(expiry) {
		return nil, errors.New("segment not in current/recent manifest")
	}
	if b := l.cache.get(name); b != nil {
		l.stats.cache.Add(uint64(len(b)))
		return b, nil
	}
	if p != nil {
		peerCtx, cancel := context.WithTimeout(ctx, 1200*time.Millisecond)
		b, err := p.request(peerCtx, name)
		cancel()
		if err == nil && validTS(b) {
			l.stats.peer.Add(uint64(len(b)))
			return b, nil
		}
	}
	b, err := l.upstream(ctx, name, maxSegment)
	if err != nil || !validTS(b) {
		return nil, errors.New("invalid origin segment")
	}
	l.stats.origin.Add(uint64(len(b)))
	l.cache.put(name, b)
	return b, nil
}
func (l *lab) serve(w http.ResponseWriter, r *http.Request) {
	prefix := "/" + l.token + "/"
	if !strings.HasPrefix(r.URL.Path, prefix) || r.URL.RawQuery != "" {
		http.NotFound(w, r)
		return
	}
	name := strings.TrimPrefix(r.URL.Path, prefix)
	w.Header().Set("Cache-Control", "no-store")
	if name == "stats" && r.Method == "GET" {
		l.mu.Lock()
		p := l.peer
		l.mu.Unlock()
		connected := 0
		if p != nil && p.connected() {
			connected = 1
		}
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(map[string]any{"peers": connected, "originBytes": l.stats.origin.Load(), "peerBytes": l.stats.peer.Load(), "uploadBytes": l.stats.upload.Load(), "cacheBytes": l.stats.cache.Load()})
		return
	}
	if (name == "offer" || name == "answer" || name == "accept" || name == "disconnect") && r.Method == "POST" {
		l.signal(w, r, name)
		return
	}
	if r.Method != "GET" {
		http.Error(w, "method", 405)
		return
	}
	if name == playlist {
		b, err := l.refresh(r.Context())
		if err != nil {
			http.Error(w, "manifest unavailable", 502)
			return
		}
		w.Header().Set("Content-Type", "application/vnd.apple.mpegurl")
		_, _ = w.Write(b)
		return
	}
	if !segmentName.MatchString(name) {
		http.NotFound(w, r)
		return
	}
	b, err := l.media(r.Context(), name)
	if err != nil {
		http.Error(w, "segment unavailable", 502)
		return
	}
	w.Header().Set("Content-Type", "video/mp2t")
	_, _ = w.Write(b)
}
func main() {
	tokenBytes := make([]byte, 32)
	if _, err := rand.Read(tokenBytes); err != nil {
		panic(err)
	}
	l := newLab(hex.EncodeToString(tokenBytes), fetch)
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		panic(err)
	}
	server := &http.Server{Handler: http.HandlerFunc(l.serve), ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 20 * time.Second, MaxHeaderBytes: 8192}
	// EOF on the parent's stdin pipe stops abandoned sessions as well.
	go func() { _, _ = io.Copy(io.Discard, os.Stdin); _ = server.Close() }()
	_ = json.NewEncoder(os.Stdout).Encode(map[string]string{"base": fmt.Sprintf("http://%s/%s/", listener.Addr(), l.token)})
	if err := server.Serve(listener); err != nil && !errors.Is(err, http.ErrServerClosed) {
		os.Exit(1)
	}
}
