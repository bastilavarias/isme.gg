# Desktop Live lab — phase 2

Livestream is a regular destination in the existing Windows desktop application. The transport is experimental and uses public test broadcasts only. Android, torrent playback, watch history and existing published releases are unchanged.

## Windows development

With the repository's pinned Flutter and existing desktop prerequisites, run the normal launcher from the repository root:

```powershell
.\setupdesktop.ps1
```

The launcher reuses compatible Go or provisions a checksum-verified portable Go SDK, builds the Pion engine, and passes its path to Flutter. Use the usual `-Test` or `-Build` options; builds bundle the engine beside the application executable. No separate variant, switch or manual Go installation is required. A public release still requires separate approval.

## Sports catalog

The Livestream page merges today's UTC fixtures, next and recent events from the official TheSportsDB v1 development API for NBA (4387), Premier League (4328), UFC (4443) and Formula 1 (4370). Non-public desktop builds additionally use the experimental ESPN NBA scoreboard for the current and previous UTC calendar dates (separate requests), with source attribution. It is an undocumented site API and is disabled in public Windows builds pending provider terms and reliability review. Exact matching team pairs and nearby kickoff times preserve TheSportsDB IDs when merging; ESPN-only events use namespaced IDs and do not imply broadcast availability. Event times are converted to local time. Data is cached for one minute per league, with automatic refresh every minute while the sports page is open and explicit refresh throttled. The free tier may return only a small number of events; app-store distribution requires a paid API subscription under the provider's current terms. No third-party artwork is loaded.

Provider options link to the official NBA League Pass, Premier League broadcaster directory, UFC events, F1 broadcast information, One Sports PH YouTube Streams and Red Bull TV. These are external viewing destinations, not verified event-specific native feeds. Availability, rights, subscription and regional restrictions are enforced by the respective providers. Sports schedules do not guarantee coverage; unknown status is not labeled live.

Direct HLS/DASH feeds are selected automatically from app-managed authorized providers. Manual manifest entry is removed from the desktop UI. The fixed public test channels remain under collapsed Advanced playback & diagnostics. Live fixtures require a confirmed available source; event schedules are not streams. No feed extraction or DRM support is included.

Reference: https://www.thesportsdb.com/docs/api and https://api.thesportsdb.com/docs_terms_of_use.php.

## Event source aggregation

Live cards automatically probe event-specific feeds from app-managed directories, without asking users to add sources. If a reported-live event has no playable app-managed direct feed, Watch opens a full-screen event-specific network discovery page automatically. It searches the existing local engine using the event title, matches both participant names (with conservative sport-specific aliases), or the full named event for racing and non-head-to-head events, and excludes replay/highlight labels. Across all supported competitions, if no exact match is returned it falls back to competition search, then sport search if no non-replay results are available. Related results are displayed separately with coverage explicitly unconfirmed. Name matches do not verify the actual broadcast or rights; the viewer must select a permitted candidate and acknowledge peer upload before playback. No matches or engine failures show a retry and official viewing option, not an empty configuration form. Upcoming and finished fixtures show event details rather than attempting a live stream. The resolver retains ordered probing and pre-playback fallback. No manual source configuration is exposed.

## Optional Ace Stream network discovery

Livestream includes Search live network. It uses the official local Ace Stream HTTP API on 127.0.0.1:6878, not a scraper or a third-party playlist. The app checks the documented get_version API and reuses an already running official engine. The ordinary interactive development launcher (`setupdesktop.ps1`) now prepares an experimental private portable runtime, without executing the vendor installer. After one-time acceptance of the vendor terms, it downloads the official 3.2.8 archive (~176 MiB), checks the pinned SHA-256, expected length and valid Authenticode publisher, bootstraps checksum-pinned official 7-Zip 26.06 without installing it, and extracts the complete engine tree and license into `%LOCALAPPDATA%\ismegg\dependencies\ace\portable-3.2.8`. The local configuration disables the bundled remote node monitoring flag. The client launches the extracted console executable on demand with dedicated state/cache directories and a requested 1 GiB cache limit. If no private runtime is present, an existing official installation is reused. The launcher checks the runtime layout and version, but cannot prove all native dependencies are available or that the engine works without registry setup. The vendor's bundled VC redistributable is not executed. A failed portable startup is reported rather than silently installing software. The detached process may remain running after exit. Tests and build/CI jobs do not download or redistribute this runtime. A standalone build on the same PC can use the prepared local cache; distribution of the extracted engine in a public isme.gg package is not implemented pending vendor terms and Windows compatibility review. Official references: https://docs.acestream.net/products/ and https://docs.acestream.net/developers/running-engine-desktop/. No publisher URL is needed for this search. Search result availability is reported by the engine, not verified rights or proof of playback.

The client reads grouped or flat results from /search, validates 40-character hexadecimal infohashes, and opens the selected permitted live broadcast through /ace/manifest.m3u8 with format=json. Only loopback session playback and control URLs are accepted, encrypted or non-live sessions are rejected, and the player attempts an explicit session stop on failure or exit. Existing media_kit playback is reused. Event-title discovery is integrated into Watch, but confirmed rights-cleared fixture-to-broadcast mapping, a public channel list, broadcast subscriptions and an independent Ace-compatible engine are not supplied. Use only broadcasts for which reception and peer redistribution are permitted.

References: https://docs.acestream.net/developers/search/ and https://docs.acestream.media/developers/start-playback/.

Mock tests cover grouped/flat search, deduplication, local session creation and stop, invalid or remote URLs, unsupported streams and unavailable engine. Real engine search and Windows playback require local integration testing.

## Independent publisher directories (v1)

The directory is a trusted publisher-operated HTTPS JSON document. The maintainer can provide up to eight public authorized endpoints with the build-time ISME_LIVE_DIRECTORIES value (comma-separated). The desktop UI does not read old manually saved publisher URLs, ask for content IDs or expose source configuration. Directories refresh automatically when Livestream opens and each minute while it is active. No verified default sports publisher is bundled; the schedule and general Ace Search still operate independently.

Example contract (illustrative identifiers and URLs, not a working broadcast):

```json
{
  "version": 1,
  "broadcasts": [
    {
      "contentId": "publisher-match-123",
      "eventId": "123",
      "nativePlayback": true,
      "expiresAt": "2026-12-02T00:00:00Z",
      "sources": [
        {
          "label": "Primary",
          "protocol": "hls",
          "url": "https://publisher.example/live.m3u8"
        }
      ]
    }
  ]
}
```

Replace example values with a publisher-assigned content ID, the actual event ID, a UTC expiry within seven days of import, and an authorized HTTPS media manifest. The publisher is responsible for producing, hosting, updating, and authorizing the media and directory. The nativePlayback field is the publisher's declaration, not independent proof of rights. Only connect trusted publishers. Up to 500 records, 12 sources per record and 256 KiB per directory response; no directory redirects. The resolver ignores expired records and uses the existing manifest availability probe. Saved public directory endpoints persist across launches. Resolved feed URLs and directory contents remain in memory while the sports page is open; expired broadcasts are ignored. Refresh requests are coalesced and throttled for 15 seconds. Duplicate content IDs across directories require an unambiguous match before playback.

This adds the directory/discovery layer, not the source-node ingest or a new P2P protocol. Publisher feeds play directly via HLS/DASH; the current peer experiment remains limited to its fixed public demo. No public publisher directory, new sports content, Ace Stream network compatibility, automatic peer discovery, or verified end-to-end Windows playback is supplied by this change.

## Internal two-session test

Manual peer pairing is no longer exposed in desktop UI. The original Go engine pairing protocol remains available to internal regression tests; use the existing loopback Go tests for transfer, cache and origin fallback validation. The public test channel in diagnostics does not require pairing. No public tracker, automatic discovery or multi-peer swarm is supplied by the Go experiment.

## Architecture and measurements

Pion WebRTC v4 over reliable data channels; native media_kit consumes an authenticated, ephemeral loopback HLS URL. Only the fixed provider-published MPEG-TS test variant is supported by the proxy; no arbitrary URL, DRM or private provider support. The origin supplies the manifest. The proxy first checks its 32 MiB/90-second bounded in-memory origin cache, then requests an eligible segment from a paired peer with a 1.2-second deadline, then falls back to HTTPS. Peer responses must have valid TS packet sync but are not cryptographically authenticated against the origin; trust paired peers. No peer-originated bytes are re-shared. No prefetch or adaptive multi-bitrate optimization.

Stats count media payload bytes (not headers, manifests, or protocol overhead). Download/upload rates use successive samples. Peer share excludes local cache hits. Buffer is the estimated demuxer buffer position minus player position. Actual end-to-end live latency is not measured. Direct player routes do not expose engine traffic counters.

## Validation

```sh
cd desktop/live-engine
go test -race -count=3 ./...
go vet ./...
ISME_LIVE_NETWORK_TEST=1 go test -v -run TestPublicDemo ./...
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -o bin/isme-live-engine.exe .
```

Server verification covers actual loopback WebRTC transfer of a synthetic TS fixture, byte-for-byte equality, origin cache miss and disconnect fallback, token and source restrictions, memory cache bounds, race checks, and retrieval of a real public test segment. A Windows x64 engine executable cross-compiles. Flutter analysis/widget tests, native Windows video rendering and cross-device peer tests have not run on SEBASTECH because Flutter/Windows runtime are absent. No app installer or release was produced.
