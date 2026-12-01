package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

const sample = "scte35-audio_eng=128000-video=1000000-123.ts"
const missing = "scte35-audio_eng=128000-video=1000000-124.ts"

func fixture(t *testing.T) (*lab, *atomic.Int32, []byte) {
	t.Helper()
	hits := &atomic.Int32{}
	data := make([]byte, 188*1500)
	for i := 0; i < len(data); i += 188 {
		data[i] = 0x47
		data[i+1] = byte(i)
	}
	l := newLab("test", func(_ context.Context, name string, _ int64) ([]byte, error) {
		if name == playlist {
			return []byte("#EXTM3U\n#EXTINF:2,\n" + sample + "\n#EXTINF:2,\n" + missing + "\n"), nil
		}
		hits.Add(1)
		return data, nil
	})
	l.loopbackOnly = true
	t.Cleanup(func() { l.replacePeer(nil) })
	if _, err := l.refresh(context.Background()); err != nil {
		t.Fatal(err)
	}
	return l, hits, data
}
func signalTest(t *testing.T, l *lab, action string, body []byte) []byte {
	t.Helper()
	r := httptest.NewRequest("POST", "/test/"+action, bytes.NewReader(body))
	w := httptest.NewRecorder()
	l.serve(w, r)
	if w.Code != 200 && w.Code != 204 {
		t.Fatalf("%s status %d: %s", action, w.Code, w.Body.String())
	}
	return w.Body.Bytes()
}
func TestPeerTransferAndFallback(t *testing.T) {
	a, aHits, data := fixture(t)
	b, bHits, _ := fixture(t)
	if _, err := a.media(context.Background(), sample); err != nil {
		t.Fatal(err)
	}
	offer := signalTest(t, a, "offer", nil)
	answer := signalTest(t, b, "answer", offer)
	signalTest(t, a, "accept", answer)
	deadline := time.Now().Add(10 * time.Second)
	for !a.peer.connected() || !b.peer.connected() {
		if time.Now().After(deadline) {
			t.Fatal("data channel never opened")
		}
		time.Sleep(20 * time.Millisecond)
	}
	got, err := b.media(context.Background(), sample)
	if err != nil || !bytes.Equal(data, got) {
		t.Fatalf("peer data differs: %v", err)
	}
	if bHits.Load() != 0 || b.stats.peer.Load() != uint64(len(data)) || aHits.Load() != 1 || a.stats.upload.Load() != uint64(len(data)) {
		t.Fatal("did not actually transfer from peer")
	}
	got, err = b.media(context.Background(), missing)
	if err != nil || !bytes.Equal(got, data) || bHits.Load() != 1 || b.stats.origin.Load() != uint64(len(data)) {
		t.Fatal("HTTP fallback failed")
	}
	signalTest(t, b, "disconnect", nil)
	if _, err = b.media(context.Background(), sample); err != nil || bHits.Load() != 2 {
		t.Fatal("disconnect fallback failed")
	}
	fmt.Printf("verified peer=%d bytes upload=%d bytes fallback=%d bytes\n", b.stats.peer.Load(), a.stats.upload.Load(), b.stats.origin.Load())
}
func TestLocalAuthAndAllowlist(t *testing.T) {
	l, hits, _ := fixture(t)
	for _, path := range []string{"/wrong/" + playlist, "/test/other.ts", "/test/../stats", "/test/stats?x=1"} {
		w := httptest.NewRecorder()
		l.serve(w, httptest.NewRequest("GET", path, nil))
		if w.Code != 404 {
			t.Fatalf("%s got %d", path, w.Code)
		}
	}
	if _, err := l.media(context.Background(), "scte35-audio_eng=128000-video=1000000-999.ts"); err == nil || hits.Load() != 0 {
		t.Fatal("allowed unknown segment")
	}
	w := httptest.NewRecorder()
	l.serve(w, httptest.NewRequest("GET", "/test/stats", nil))
	var stats map[string]int
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &stats) != nil || stats["peers"] != 0 {
		t.Fatal("bad stats")
	}
	l.upstream = func(context.Context, string, int64) ([]byte, error) {
		return []byte("#EXTM3U\nhttps://evil.invalid/foo.ts\n"), nil
	}
	if _, err := l.refresh(context.Background()); err == nil {
		t.Fatal("accepted foreign URL")
	}
	l.upstream = func(context.Context, string, int64) ([]byte, error) {
		return []byte("#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"https://evil.invalid/key\"\n" + sample + "\n"), nil
	}
	if _, err := l.refresh(context.Background()); err == nil {
		t.Fatal("accepted key")
	}
}
func TestPublicDemo(t *testing.T) {
	if os.Getenv("ISME_LIVE_NETWORK_TEST") != "1" {
		t.Skip("opt-in network test")
	}
	l := newLab("test", fetch)
	manifest, err := l.refresh(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	var name string
	for _, line := range strings.Split(string(manifest), "\n") {
		if segmentName.MatchString(line) {
			name = line
		}
	}
	if name == "" {
		t.Fatal("no segment")
	}
	got, err := l.media(context.Background(), name)
	if err != nil || !validTS(got) {
		t.Fatalf("real segment failed: %v", err)
	}
	fmt.Printf("live origin segment: %d bytes, MPEG-TS sync valid\n", len(got))
}
func TestCacheBound(t *testing.T) {
	l, _, _ := fixture(t)
	for i := 0; i < 20; i++ {
		l.cache.put(fmt.Sprint(i), make([]byte, maxSegment))
	}
	if l.cache.size > maxCache {
		t.Fatal("unbounded cache")
	}
	if validTS([]byte(strings.Repeat("x", 188))) {
		t.Fatal("accepted invalid TS")
	}
}
