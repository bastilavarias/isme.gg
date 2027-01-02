# isme-sources

Lightweight Go HTTP microservice for parallel media source aggregation. Returns normalized JSON source descriptors (`torrent` primary, `http` fallback) and never proxies or streams media bytes.

## Deployment (SEBASTECH Home Network)

Default bind: `192.168.1.109:18772`.

```sh
cp .env.example .env
go test -p 2 -v ./...
docker compose up -d --build
```

Point a Cloudflare Tunnel subdomain at `192.168.1.109:18772`, then pass `--dart-define=ISME_SOURCES_BASE_URL=<your-https-origin>` when building the Android app.

## API

- `GET /healthz` — liveness
- `GET /readyz` — SQLite cache readiness + configured provider count
- `GET /v1/source-rules` — hot-reloading source ranking/blocking rules with `ETag` / `304 Not Modified` (merges crowd-demoted hashes)
- `POST /v1/source-reports` — anonymous IP-rate-limited bad-source reports (`{ imdbId, infoHash, reason }`); auto-demotes hashes hitting the 24h threshold
- `GET /v1/sources/movie/{imdbId}` — parallel fan-out, merged & ranked (`torrent` first, `http` fallback)
- `GET /v1/sources/tv/{imdbId}/{season}/{episode}` — episodic parallel fan-out
- `GET /v1/availability/{kind}/{id}` — availability status (`found`, `limited`, `unavailable`, `unverified`)
