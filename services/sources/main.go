package main

import (
	"context"
	"fmt"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strconv"
	"syscall"
	"time"
)

func main() {
	if len(os.Args) > 1 && os.Args[1] == "healthcheck" {
		os.Exit(runHealthcheck())
	}

	dbPath := os.Getenv("SOURCES_DB")
	if dbPath == "" {
		dbPath = "/data/sources.db"
	}
	cache, err := OpenCache(dbPath)
	if err != nil {
		log.Fatalf("open cache: %v", err)
	}
	defer cache.Close()

	timeout := defaultProviderWait
	if raw := os.Getenv("PROVIDER_TIMEOUT_MS"); raw != "" {
		if ms, err := strconv.Atoi(raw); err == nil && ms >= 500 && ms <= 15000 {
			timeout = time.Duration(ms) * time.Millisecond
		}
	}

	providers := defaultProvidersFromEnv(os.Getenv)
	client := &http.Client{
		Timeout: timeout + 2*time.Second,
		Transport: &http.Transport{
			MaxIdleConns:        32,
			MaxIdleConnsPerHost: 8,
			IdleConnTimeout:     60 * time.Second,
		},
	}

	svc := NewService(cache, client, providers, timeout)
	rulesPath := os.Getenv("SOURCE_RULES_PATH")
	if rulesPath == "" {
		rulesPath = "/config/source-rules.json"
	}
	svc.SetRulesStore(NewRulesStore(rulesPath, defaultRulesReloadPeriod))
	listenAddr := os.Getenv("LISTEN_ADDR")
	if listenAddr == "" {
		listenAddr = ":8080"
	}
	srv := &http.Server{
		Addr:              listenAddr,
		Handler:           svc.Routes(),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	errCh := make(chan error, 1)
	go func() {
		log.Printf("isme-sources listening on %s (%d providers)", listenAddr, len(providers))
		errCh <- srv.ListenAndServe()
	}()

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
	select {
	case sig := <-sigCh:
		log.Printf("shutting down on %s", sig)
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(ctx)
	case err := <-errCh:
		if err != nil && err != http.ErrServerClosed {
			log.Fatalf("server failed: %v", err)
		}
	}
}

func runHealthcheck() int {
	client := &http.Client{Timeout: 2500 * time.Millisecond}
	target := (&url.URL{
		Scheme: "http",
		Host:   net.JoinHostPort("127.0.0.1", "8080"),
		Path:   "/readyz",
	}).String()
	resp, err := client.Get(target)
	if err != nil {
		fmt.Fprintf(os.Stderr, "healthcheck failed: %v\n", err)
		return 1
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		fmt.Fprintf(os.Stderr, "healthcheck HTTP %d\n", resp.StatusCode)
		return 1
	}
	return 0
}
