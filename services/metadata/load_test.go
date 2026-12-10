package main

import (
	"encoding/json"
	"fmt"
	"isme.gg/metadata/app/services"
	"net/http/httptest"
	"path/filepath"
	"sort"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// Local fixture-only workload. This is a request-count test, not concurrent DAU
// or a production throughput claim. No network or TMDB credentials are used.
func TestFixtureCatalogLoad(t *testing.T) {
	for _, count := range []int{1000, 10000} {
		t.Run(fmt.Sprint(count), func(t *testing.T) {
			s, err := services.Open(filepath.Join(t.TempDir(), "cache.db"), "", "fixture")
			if err != nil {
				t.Fatal(err)
			}
			defer s.Close()
			regions := []string{"GLOBAL", "PH", "US", "GB", "KR", "JP", "IN", "ID", "BR"}
			for _, phase := range []string{"cold", "warm"} {
				latency := make([]time.Duration, count)
				var next, hits, misses, bad, unavailable atomic.Int64
				var wg sync.WaitGroup
				start := time.Now()
				for worker := 0; worker < 16; worker++ {
					wg.Add(1)
					go func() {
						defer wg.Done()
						for {
							i := int(next.Add(1)) - 1
							if i >= count {
								return
							}
							region := regions[i%len(regions)]
							begin := time.Now()
							code, body, cache := s.Handle(httptest.NewRequest("GET", "/v1/catalog/home?region="+region, nil))
							latency[i] = time.Since(begin)
							var result struct {
								Schema int    `json:"schema"`
								Mode   string `json:"mode"`
								Data   struct {
									Region string `json:"region"`
								} `json:"data"`
							}
							if code != 200 {
								if unavailable.Add(1) <= 3 {
									t.Logf("request %d: HTTP %d cache=%s body=%s", i, code, cache, body)
								}
								continue
							}
							if json.Unmarshal(body, &result) != nil || result.Schema != 1 || result.Mode != "fixture" || result.Data.Region != region {
								bad.Add(1)
							}
							if cache == "HIT" {
								hits.Add(1)
							} else if cache == "MISS" {
								misses.Add(1)
							} else {
								bad.Add(1)
							}
						}
					}()
				}
				wg.Wait()
				elapsed := time.Since(start)
				sort.Slice(latency, func(i, j int) bool { return latency[i] < latency[j] })
				t.Logf("%s requests=%d workers=16 duration=%s hit=%d miss=%d invalid=%d unavailable=%d p50=%s p95=%s p99=%s", phase, count, elapsed, hits.Load(), misses.Load(), bad.Load(), unavailable.Load(), latency[count/2], latency[count*95/100], latency[count*99/100])
				if unavailable.Load() != 0 || bad.Load() != 0 || hits.Load()+misses.Load() != int64(count) || (phase == "warm" && hits.Load() != int64(count)) {
					t.Fatal("load contract failed")
				}
			}
		})
	}
}
