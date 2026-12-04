# isme.gg presence

Optional, anonymous concurrent app-session counter. No database, user accounts, media data, persistent identifiers, request logging, or third-party libraries. Only a random UUID v4 and its latest server timestamp are kept in RAM.

## Run

From this directory:

```sh
go test -race ./...
docker compose up -d --build
curl http://127.0.0.1:18768/healthz
```

Host-based tunnel origin defaults to `http://127.0.0.1:18768`. For a LAN-based tunnel, set `PRESENCE_BIND_IP` in the local `.env` file to the server's LAN IP and recreate the container with `docker compose up -d`. Use that IP with port 18768 as the origin. If the tunnel runs inside Docker, configure it to reach the service through a shared Docker network instead; loopback inside a tunnel container is not the host. Do not expose the raw port publicly. Set `PRESENCE_PORT` if the host port conflicts. The external tunnel hostname is configured separately by the owner.

## API

`POST /presence` and `DELETE /presence` both accept JSON:
```json
{"session_id":"550e8400-e29b-41d4-a716-446655440000"}
```
Both return `{"online":1}` (count varies). POST refreshes or adds a session; DELETE removes it idempotently. Expiration: 90 seconds after last heartbeat. Health: `GET /healthz`. Responses are not cacheable.

Client contract: generate one cryptographically random UUID v4 per app process, send POST immediately on startup/resume and every 30 seconds while active, best-effort DELETE on close/background when not playing. Serialize lifecycle operations and ignore outdated responses. Use a 3-second timeout; hide the whole indicator on failure, never show red or errors, recover automatically. Do not gate startup or playback. No URL is baked into the app yet.

Count is approximate: anonymous clients may spoof sessions, and ungraceful exits linger until expiration. A single replica is required; restart resets all sessions. A 20,000-session cap bounds memory; at capacity new sessions receive 503. Apply abuse limits at the tunnel edge if needed, disable unnecessary access logs, and disclose the opt-out before release. The tunnel/network provider necessarily processes IP addresses; this service does not store them.

Container runs as UID 65532 with a read-only root filesystem and all capabilities dropped. SEBASTECH rejects the optional Docker `no-new-privileges:true` setting at process startup (`operation not permitted`), so it is not enabled here.

Stop: `docker compose down`.
