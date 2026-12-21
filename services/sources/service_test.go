package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"
)

func TestParallelFanOutTorrentsFirstHTTPFallbackAndCache(t *testing.T) {
	var torrentCalls atomic.Int32
	torrentSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		torrentCalls.Add(1)
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{
			"streams": [
				{
					"name": "Torrentio\n1080p",
					"title": "Big.Buck.Bunny.2008.1080p.WEB-DL.x264.mkv\n👤 95 💾 1.4 GB",
					"infoHash": "0123456789abcdef0123456789abcdef01234567",
					"fileIdx": 0,
					"sources": ["tracker:udp://tracker.opentrackr.org:1337/announce"]
				},
				{
					"name": "Torrentio\n720p",
					"title": "Big.Buck.Bunny.2008.720p.CAM.mp4\n👤 500 💾 800 MB",
					"infoHash": "1111111111111111111111111111111111111111"
				}
			]
		}`))
	}))
	defer torrentSrv.Close()

	sampleHLS := "https" + "://cdn.example.invalid/bunny/master.m3u8"
	sampleRef := "https" + "://example.invalid/"
	unsafeLocal := "https" + "://127.0.0.1/secret.m3u8"

	httpSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = fmt.Fprintf(w, `{
			"streams": [
				{
					"name": "Direct\n1080p",
					"title": "Big Buck Bunny (1080p HLS)",
					"url": %q,
					"behaviorHints": {
						"proxyHeaders": {
							"request": {
								"Referer": %q,
								"Authorization": "should-be-stripped"
							}
						}
					}
				},
				{
					"name": "Unsafe",
					"title": "Local SSRF",
					"url": %q
				}
			]
		}`, sampleHLS, sampleRef, unsafeLocal)
	}))
	defer httpSrv.Close()

	brokenSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusTooManyRequests)
	}))
	defer brokenSrv.Close()

	cache, err := OpenCache(":memory:")
	if err != nil {
		t.Fatalf("open cache: %v", err)
	}
	defer cache.Close()

	providers := []ProviderConfig{
		{Name: "torrentio", BaseURL: torrentSrv.URL, Kind: "stremio-torrent"},
		{Name: "httpaddon", BaseURL: httpSrv.URL, Kind: "stremio-http", AllowHTTP: true},
		{Name: "broken", BaseURL: brokenSrv.URL, Kind: "stremio-torrent"},
	}
	svc := NewService(cache, torrentSrv.Client(), providers, 2*time.Second)
	handler := svc.Routes()

	// First request -> MISS
	req := httptest.NewRequest(http.MethodGet, "/v1/sources/movie/tt1254207", nil)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
	}
	if rec.Header().Get("X-Sources-Cache") != "MISS" {
		t.Fatalf("expected MISS, got %q", rec.Header().Get("X-Sources-Cache"))
	}

	var resp SourcesResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if resp.Responded != 2 || resp.Failed != 1 {
		t.Fatalf("expected 2 responded / 1 failed, got %d / %d", resp.Responded, resp.Failed)
	}
	if len(resp.Sources) != 2 {
		t.Fatalf("expected 2 sources (1 torrent + 1 safe http, CAM & SSRF filtered), got %d: %+v", len(resp.Sources), resp.Sources)
	}
	if resp.Sources[0].Transport != "torrent" || resp.Sources[0].Seeders != 95 {
		t.Fatalf("expected torrent first, got %+v", resp.Sources[0])
	}
	if resp.Sources[1].Transport != "http" || resp.Sources[1].URL != sampleHLS {
		t.Fatalf("expected http fallback second, got %+v", resp.Sources[1])
	}
	if resp.Sources[1].Headers["Referer"] != sampleRef {
		t.Fatalf("expected Referer header preserved, got %+v", resp.Sources[1].Headers)
	}
	if _, leaked := resp.Sources[1].Headers["Authorization"]; leaked {
		t.Fatalf("expected Authorization header stripped")
	}

	// Second request -> HIT (no extra upstream call)
	req2 := httptest.NewRequest(http.MethodGet, "/v1/sources/movie/tt1254207", nil)
	rec2 := httptest.NewRecorder()
	handler.ServeHTTP(rec2, req2)
	if rec2.Header().Get("X-Sources-Cache") != "HIT" {
		t.Fatalf("expected HIT, got %q", rec2.Header().Get("X-Sources-Cache"))
	}
	if torrentCalls.Load() != 1 {
		t.Fatalf("expected 1 upstream call, got %d", torrentCalls.Load())
	}

	// Availability endpoint reuses cache
	req3 := httptest.NewRequest(http.MethodGet, "/v1/availability/movie/tt1254207", nil)
	rec3 := httptest.NewRecorder()
	handler.ServeHTTP(rec3, req3)
	if rec3.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec3.Code)
	}
	var avail AvailabilityResponse
	if err := json.Unmarshal(rec3.Body.Bytes(), &avail); err != nil {
		t.Fatalf("decode availability: %v", err)
	}
	if avail.Status != "found" {
		t.Fatalf("expected found, got %q", avail.Status)
	}
}

func TestTorznabXMLParsing(t *testing.T) {
	torznabSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/xml")
		_, _ = w.Write([]byte(`<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:torznab="urn:torznab:feed">
  <channel>
    <item>
      <title>Test.Film.2025.1080p.WEB-DL.mkv</title>
      <size>2147483648</size>
      <torznab:attr name="infohash" value="abcdef0123456789abcdef0123456789abcdef01" />
      <torznab:attr name="seeders" value="42" />
    </item>
  </channel>
</rss>`))
	}))
	defer torznabSrv.Close()

	cache, err := OpenCache(":memory:")
	if err != nil {
		t.Fatalf("open cache: %v", err)
	}
	defer cache.Close()

	svc := NewService(cache, torznabSrv.Client(), []ProviderConfig{
		{Name: "torznab", BaseURL: torznabSrv.URL, Kind: "torznab", APIKey: "k"},
	}, 2*time.Second)

	req := httptest.NewRequest(http.MethodGet, "/v1/sources/movie/tt7654321", nil)
	rec := httptest.NewRecorder()
	svc.Routes().ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	var resp SourcesResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("decode: %v", err)
	}
	if len(resp.Sources) != 1 || resp.Sources[0].Seeders != 42 || resp.Sources[0].Quality != "1080p" {
		t.Fatalf("unexpected torznab sources: %+v", resp.Sources)
	}
}

func TestHTTPStreamJunkAndForeignDubFiltering(t *testing.T) {
	httpSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{
			"streams": [
				{
					"name": "🔒 4K/1080p",
					"title": "Original Audio [FREE TRIAL]",
					"url": "https://cdn.example.invalid/trial.mp4"
				},
				{
					"name": "🌐 720p",
					"title": "Audio Latino [FREE]",
					"url": "https://cdn.example.invalid/latino.mp4"
				},
				{
					"name": "🌐 720p",
					"title": "Türkçe Ses [FREE]",
					"url": "https://cdn.example.invalid/turkish.mp4"
				},
				{
					"name": "🌐",
					"title": "✅ OTHER VERSION",
					"url": "https://cdn.example.invalid/other.mp4"
				},
				{
					"name": "🌐 480p - VLC Player",
					"title": "Original Audio [FREE]",
					"url": "https://cdn.example.invalid/clean.mp4"
				}
			]
		}`))
	}))
	defer httpSrv.Close()

	cache, err := OpenCache(":memory:")
	if err != nil {
		t.Fatalf("open cache: %v", err)
	}
	defer cache.Close()

	svc := NewService(cache, httpSrv.Client(), []ProviderConfig{
		{Name: "notorrent", BaseURL: httpSrv.URL, Kind: "stremio-http", AllowHTTP: true},
	}, 2*time.Second)

	req := httptest.NewRequest(http.MethodGet, "/v1/sources/movie/tt34385689", nil)
	rec := httptest.NewRecorder()
	svc.Routes().ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	var resp SourcesResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("decode: %v", err)
	}
	if len(resp.Sources) != 1 || resp.Sources[0].URL != "https://cdn.example.invalid/clean.mp4" {
		t.Fatalf("expected only clean Original Audio [FREE] stream, got %+v", resp.Sources)
	}
}
