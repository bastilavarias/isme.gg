# isme-metadata (P1-A LAN staging)

Independent Go/Goravel 1.18.1 HTTP microservice. Metadata JSON only; no playback, source discovery, media transfer, accounts or viewing history. Presence is independent and unchanged. SQLite WAL via database/sql and modernc.org/sqlite (no ORM needed for the single cache table). Goravel Gin driver supplies routing; a bounded standard HTTP server owns the lifecycle. No Redis or external database.

## Local deployment

SEBASTECH LAN staging: `http://192.168.1.109:18771`. Ports 18769/18770 were already in use; bind to the approved LAN address, not all interfaces. Do not port-forward. Docker uses the existing default bridge because its automatic subnet pool is exhausted. No Cloudflare or public ingress configured.

From this directory, run `go test -p 2 ./...`. Configure local ignored `.env` based on `.env.example`, then `docker compose up -d --build`. Normal Dockerfile builds CGO-free with cached Go dependencies. Because the first full Docker compile timed out on this host, staging uses the separate `Dockerfile.local` with a statically linked host-built binary:
```sh
go build -p 2 -ldflags '-s -w -linkmode external -extldflags=-static' -o build/metadata .
docker compose up -d --build
```
Set `METADATA_DOCKERFILE=Dockerfile.local` in local .env for this fallback. It is for fixture staging; glibc emitted static DNS/user lookup warnings. Use the regular CGO-free Dockerfile and verify live HTTPS/DNS before enabling real upstream access. The regular image build has not yet completed successfully. No committed binary or secret. Goravel initializes a random process-local APP_KEY because this service uses no persistent encrypted sessions; optionally supply a private APP_KEY in deployment environment for future use.

## API

All routes GET. `/healthz` liveness, `/readyz` DB readiness, `/v1/catalog/regions`, `/v1/catalog/home?region=GLOBAL`, `/v1/movies/{id}`, `/v1/tv/{id}`, `/v1/tv/{id}/seasons/{season}`, `/v1/search?q=example&page=1`, `/v1/genres`. Responses for metadata contain schema=1, mode, data; cache header MISS/HIT/STALE/BYPASS. All responses no-store at HTTP layer for staging. GLOBAL, PH, US, GB, KR, JP, IN, ID, BR are initial proposed regions. Regional rows use origin-country discovery, not local viewing rankings. Movies/TV details check returned ID; season parent ID is derived from the request, not independent evidence. This is not a content identity service.

Fixture mode returns labeled synthetic metadata; don't wire it into production clients. Owner authorized the existing read token, configured privately on SEBASTECH. LAN live mode is deployed and verified on 192.168.1.109:18771: health/readiness OK, GLOBAL and PH Home each returned HTTP 200 with ten weekly movies and ten weekly TV titles. Observed first requests 3568/3096 ms and cache hits 3/3 ms. Container idle snapshot 11.43 MiB, 0.00% CPU. The CGO-free host build timed out; Dockerfile.local static host build succeeded with glibc warnings, and live DNS/TLS worked in the deployed container. Reproducible CGO-free image remains pending. No public ingress or APK build yet. Review permissions, attribution, cache retention, upstream response contracts and current API behavior before live use.

## Platform catalog extension

GET /v1/platforms?region=JP returns the supported regional provider directory (GLOBAL is artwork only). GET /v1/catalog/platform?region=JP&platform=netflix&kind=movie&row=popular returns validated, country-scoped metadata for supported brand, movie/TV and popular/recent/rated (Crunchyroll TV anime) rows. GET /v1/platform/availability?region=JP&kind=movie&id=129 returns verified brand keys for an exact TMDB title. Provider IDs are derived from the server directory, not supplied by clients. Directory TTL 24h and catalog/availability TTL 12h; shared cache, request budgets, coalescing and upstream limits apply. No upstream credentials are sent to clients. Live tunnel smoke tests returned 20 Netflix movies each for PH and JP after redeployment; subscription availability is metadata, not playback access.

## Caching and safety

- Mode, schema, kind, region, canonical ID, season and page are distinct cache dimensions. SQLite volume survives restart. 400 entries max, each 256 KiB, maximum DB pages configured; WAL is checkpointed automatically. Expired entries pruned on write. No persisted search queries or search results. Search remains uncached except coalescing concurrent identical requests.
- Home TTL 1h global / 2h regional; movie 24h; series and season 6h; genres 7d. Up to 24h beyond expiry on upstream failure (subject to actual licensing). Home now has worldwide trending, separate weekly TMDB movie and TV rows (Top 10 only when ten distinct titles exist), popular movies/TV, recent releases within a 90-day window and regional origin rows. Cache key version v2 prevents reuse of old home snapshots. Upcoming releases and separate shared row cache remain pending.
- Concurrent misses coalesced per key, 64 metadata requests and 16 active refreshes, 4 upstream calls concurrent, 5 requests/s with burst 2, per-call timeout 6s, fill deadline 18s. 429 backoff honors supported Retry-After. Upstream URLs fixed; no arbitrary proxy, redirects, or request query logging added. No detailed metrics endpoint, scheduled refresh or separate memory cache yet.
- Docker memory limit 256 MiB, GOMEMLIMIT 128 MiB, CPU limit 0.5, read-only filesystem except dedicated volume and tmpfs, non-root UID 65532, capped logs. Container health checks every 30s.
- Stop/rollback: `docker compose stop metadata` (retains cache); `docker compose down` removes service only, no volume removal. Do not touch presence. The shared Flutter Home metadata adapter is implemented, but the staging service remains fixture-only until authorized live credentials and a secure endpoint are available. No public release or version change.

## Verification

`go test -p 2 -v ./...`: Goravel HTTP route tests (all nine endpoint shapes, duplicate/invalid query, cache MISS/HIT, regional/type isolation, search bypass), mock upstream coalescing with 16 callers, persistence across DB reopen, 429 stale fallback/backoff, returned-ID mismatch rejection. No real TMDB requests. LAN health and readiness checked, global MISS then HIT, PH separate MISS. Mocked regional/weekly/recent contract and local fixture batches of 1,000 and 10,000 cold/warm requests passed with 16 workers in the latest run. These are in-process request-count tests, not live throughput or DAU measurements. Live API, CDN, race detector, network/container load and device QA remain pending.

## Client integration and activation gate

The shared Flutter metadata-only panel accepts a build-time `ISME_METADATA_BASE_URL` HTTPS origin. Android private preview workflow reads it from a repository variable (not a credential); empty/unconfigured means the panel explains the limitation and the existing catalog remains available. No cleartext LAN exception, public tunnel or credential injection into an APK. Client snapshots are validated, keyed by endpoint and region, expire after 24 hours and reject fixture envelopes. Search and existing title/playback routes remain independent; the new regional shelves present metadata details, not verified media availability. Details/search/season migration to this service and full integrated catalog parity are not complete. Before activation: obtain a separately authorized server read token and confirm TMDB terms; configure a private ignored environment file and verify a reproducible CGO-free image, DNS/HTTPS, live contract, latency, resource limits and cache retention; approve HTTPS ingress and abuse protection separately; configure the non-secret endpoint only after these gates. Do not copy signing-environment credentials or use synthetic data in real clients.
