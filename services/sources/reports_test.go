package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestSourceReportsCrowdDemotionMergesIntoRulesAndRateLimits(t *testing.T) {
	cache, err := OpenCache(":memory:")
	if err != nil {
		t.Fatalf("open cache: %v", err)
	}
	defer cache.Close()

	svc := NewService(cache, nil, nil, 2*time.Second)
	reports, err := NewReportStore(cache, "test-salt-123")
	if err != nil {
		t.Fatalf("new report store: %v", err)
	}
	reports.demoteThreshold = 3
	reports.maxReportsPerHour = 4
	svc.SetReportStore(reports)
	handler := svc.Routes()

	badHash := "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
	postReport := func(ip, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPost, "/v1/source-reports", bytes.NewBufferString(body))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("CF-Connecting-IP", ip)
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		return rec
	}

	// 1. Validation rejections
	for _, bad := range []string{
		`{"imdbId":"bad","infoHash":"` + badHash + `","reason":"cam"}`,
		`{"imdbId":"tt21357150","infoHash":"short","reason":"cam"}`,
		`{"imdbId":"tt21357150","infoHash":"` + badHash + `","reason":"spam"}`,
		`not json`,
	} {
		rec := postReport("203.0.113.1", bad)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("expected 400 for %s, got %d", bad, rec.Code)
		}
	}

	// 2. Duplicate votes from same IP do not inflate distinct count
	payload := `{"imdbId":"tt21357150","infoHash":"` + badHash + `","reason":"wrong_audio"}`
	rec1 := postReport("203.0.113.10", payload)
	if rec1.Code != http.StatusAccepted {
		t.Fatalf("expected 202, got %d: %s", rec1.Code, rec1.Body.String())
	}
	rec1Dup := postReport("203.0.113.10", payload)
	var resp1 SourceReportResponse
	_ = json.Unmarshal(rec1Dup.Body.Bytes(), &resp1)
	if resp1.DistinctVotes != 1 || resp1.Demoted {
		t.Fatalf("duplicate IP should stay at 1 vote, got %+v", resp1)
	}

	// 3. Distinct reporters hit threshold (3) -> auto-demoted into /v1/source-rules
	_ = postReport("203.0.113.11", payload)
	rec3 := postReport("203.0.113.12", payload)
	var resp3 SourceReportResponse
	_ = json.Unmarshal(rec3.Body.Bytes(), &resp3)
	if resp3.DistinctVotes != 3 || !resp3.Demoted {
		t.Fatalf("expected 3 distinct votes & demoted=true, got %+v", resp3)
	}

	rulesReq := httptest.NewRequest(http.MethodGet, "/v1/source-rules", nil)
	rulesRec := httptest.NewRecorder()
	handler.ServeHTTP(rulesRec, rulesReq)
	if rulesRec.Code != http.StatusOK {
		t.Fatalf("expected 200 from /v1/source-rules, got %d", rulesRec.Code)
	}
	var rules SourceRules
	if err := json.Unmarshal(rulesRec.Body.Bytes(), &rules); err != nil {
		t.Fatalf("decode rules: %v", err)
	}
	tr, ok := rules.Titles["tt21357150"]
	if !ok || len(tr.BlockHashes) != 1 || tr.BlockHashes[0] != badHash {
		t.Fatalf("expected crowd-demoted hash %s in rules, got %+v", badHash, tr)
	}

	// 4. Per-IP hourly rate limit (4 allowed, 5th returns 429)
	for i := 0; i < 4; i++ {
		r := postReport("198.51.100.5", payload)
		if r.Code != http.StatusAccepted {
			t.Fatalf("call %d expected 202, got %d", i+1, r.Code)
		}
	}
	rlRec := postReport("198.51.100.5", payload)
	if rlRec.Code != http.StatusTooManyRequests {
		t.Fatalf("expected 429 after rate limit, got %d", rlRec.Code)
	}
}
