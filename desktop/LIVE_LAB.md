# Desktop Live lab — phase 2

Livestream is a regular destination in the existing Windows desktop application. The transport is experimental and uses public test broadcasts only. Android, torrent playback, watch history and existing published releases are unchanged.

## Windows development

With the repository's pinned Flutter and existing desktop prerequisites, run the normal launcher from the repository root:

```powershell
.\setupdesktop.ps1
```

The launcher reuses compatible Go or provisions a checksum-verified portable Go SDK, builds the Pion engine, and passes its path to Flutter. Use the usual `-Test` or `-Build` options; builds bundle the engine beside the application executable. No separate variant, switch or manual Go installation is required. A public release still requires separate approval.

## Sports catalog

The Livestream page loads today's UTC fixtures and the next available event from the official TheSportsDB v1 development API for NBA (4387), Premier League (4328), UFC (4443) and Formula 1 (4370). Event times are converted to local time. Data is cached for five minutes per league in the active page, and explicit refresh is throttled. The free tier may return only a small number of events; app-store distribution requires a paid API subscription under the provider's current terms. No third-party artwork is loaded.

Provider options link to the official NBA League Pass, Premier League broadcaster directory, UFC events, F1 broadcast information, One Sports PH YouTube Streams and Red Bull TV. These are external viewing destinations, not verified event-specific native feeds. Availability, rights, subscription and regional restrictions are enforced by the respective providers. Sports schedules do not guarantee coverage; unknown status is not labeled live.

The authorized-manifest dialog permits direct HTTPS HLS (.m3u8) or DASH (.mpd) playback supplied by the user. It requires an explicit permission acknowledgment, rejects credentials in the URL authority and does not enable P2P for custom manifests. No feed extraction or DRM support is included. The three test engine options remain available below the sports catalog. In-app automatic sports stream resolution is blocked on a provider that permits native playback, with explicit redistribution permission needed separately for P2P.

Reference: https://www.thesportsdb.com/docs/api and https://api.thesportsdb.com/docs_terms_of_use.php.

## Event source aggregation

Click any sports event to open its source picker. The `LiveFeedProvider` interface accepts event-specific source adapters; the current local provider stores explicitly supplied sources in memory while the Livestream page is open, including labels and engine compatibility. Add authorized direct HTTPS HLS or DASH manifests, then choose a source or use Auto select available source. The resolver probes configured manifests in insertion order, rejects redirects and non-manifest responses, and skips unavailable sources. This is pre-playback fallback, not seamless failover after video decoding begins. Signed URLs are not persisted. No site-specific extraction, broadcast rights, automatic sports feeds or peer redistribution for custom manifests are implemented.

## Optional Ace Stream network discovery

Livestream includes Search live network. It uses the official local Ace Stream HTTP API on 127.0.0.1:6878, not a scraper or a third-party playlist. The app checks the documented get_version API and reuses an already running official engine. The ordinary interactive development launcher (`setupdesktop.ps1`) now prepares an experimental private portable runtime, without executing the vendor installer. After one-time acceptance of the vendor terms, it downloads the official 3.2.8 archive (~176 MiB), checks the pinned SHA-256, expected length and valid Authenticode publisher, bootstraps checksum-pinned official 7-Zip 26.06 without installing it, and extracts the complete engine tree and license into `%LOCALAPPDATA%\ismegg\dependencies\ace\portable-3.2.8`. The local configuration disables the bundled remote node monitoring flag. The client launches the extracted console executable on demand with dedicated state/cache directories and a requested 1 GiB cache limit. If no private runtime is present, an existing official installation is reused. The launcher checks the runtime layout and version, but cannot prove all native dependencies are available or that the engine works without registry setup. The vendor's bundled VC redistributable is not executed. A failed portable startup is reported rather than silently installing software. The detached process may remain running after exit. Tests and build/CI jobs do not download or redistribute this runtime. A standalone build on the same PC can use the prepared local cache; distribution of the extracted engine in a public isme.gg package is not implemented pending vendor terms and Windows compatibility review. Official references: https://docs.acestream.net/products/ and https://docs.acestream.net/developers/running-engine-desktop/. No publisher URL is needed for this search. Search result availability is reported by the engine, not verified rights or proof of playback.

The client reads grouped or flat results from /search, validates 40-character hexadecimal infohashes, and opens the selected permitted live broadcast through /ace/manifest.m3u8 with format=json. Only loopback session playback and control URLs are accepted, encrypted or non-live sessions are rejected, and the player attempts an explicit session stop on failure or exit. Existing media_kit playback is reused. No automatic sports event mapping, public channel list, broadcast subscriptions, or independent Ace-compatible engine is supplied. Use only broadcasts for which reception and peer redistribution are permitted.

References: https://docs.acestream.net/developers/search/ and https://docs.acestream.media/developers/start-playback/.

Mock tests cover grouped/flat search, deduplication, local session creation and stop, invalid or remote URLs, unsupported streams and unavailable engine. Real engine search and Windows playback require local integration testing.

## Independent publisher directories (v1)

The directory is an opt-in HTTPS JSON document operated by a trusted content publisher. On Livestream, open the gear icon (Advanced livestream settings) to save up to eight trusted public HTTPS directory URLs. The app restores them automatically, refreshes them when entering Livestream and every minute while open, and attempts to select a compatible source when an event is clicked. The separate source-list button retains manual selection. Public directory URLs (no credentials or query strings) are stored in SharedPreferences; a deployment can set initial defaults with the Dart define `ISME_LIVE_DIRECTORIES` (comma-separated). No verified default sports provider is bundled, so an unconfigured app still lists schedules only. The event picker matches TheSportsDB event IDs to the publisher's entries. Open content ID also looks up an individual broadcast directly, including one that is absent from the current sports schedule. The IDs are publisher-scoped and are not Ace Stream identifiers.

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

## Two-session test

1. Launch two development instances (or two trusted computers on the same LAN). Open Livestream → Play Peer-assisted HLS in both.
2. Session A: Pair peer → Create offer → Copy pairing code.
3. Session B: paste offer → Create answer → Copy pairing code.
4. Session A: paste answer → Accept answer. Check that peers becomes 1.
5. Play the same channel. If one decoder has already fetched a requested segment, the other can receive it from that peer. Look for increasing P2P and upload bytes. A connected peer alone does not guarantee a cache hit.
6. Disconnect a peer. Playback requests fall back to the origin. Direct HLS and DASH remain available.

The codes contain session descriptions and potentially local IP addresses. Only exchange with trusted testers. No public tracker, STUN/TURN configuration, automatic discovery, public media relay, or multi-peer swarm. Host-only ICE primarily targets the same LAN. NAT/firewall and Windows cross-device behavior need validation. Use only media for which peer redistribution is authorized.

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
