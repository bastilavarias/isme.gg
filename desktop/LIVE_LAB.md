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

External viewing and subscription links are no longer displayed in Livestream. Sports schedules do not guarantee coverage; unknown status is not labeled live.

Direct HLS/DASH feeds are selected automatically from app-managed authorized providers. Manual manifest entry is removed from the desktop UI. The fixed public test channels remain under collapsed Advanced playback & diagnostics. Live fixtures require a confirmed available source; event schedules are not streams. No feed extraction or DRM support is included.

Reference: https://www.thesportsdb.com/docs/api and https://api.thesportsdb.com/docs_terms_of_use.php.

## Event source aggregation

Watch opens the native player and prioritizes trusted publisher-mapped HLS/DASH or Ace Stream feeds. Version 2 directories identify fixtures by provider-qualified event IDs, competition and an active UTC coverage window. Direct manifests are probed before playback; mapped Ace IDs use the existing local engine. If no mapped source exists, the previous in-player Ace discovery panel is restored, with user-selected permitted broadcasts and unconfirmed coverage labeled honestly. The discovery service is independent of the widget tree. The fallback waits for structured event broadcaster metadata, prefills the first actual channel name and searches up to six distinct scheduled names in bounded batches. It never automatically submits a fixture title, league name, sport name or inferred regional alias. ESPN geoBroadcasts is preferred over legacy broadcast labels for the same name: known non-TV media types (including Streaming and Radio) are excluded from automatic channel lookup. Legacy listings without a medium remain unverified hints. Search results retain the engine's optional channel ID, territory, languages, categories and availability data; exact names and comparable territory codes are checked without claiming that a result identifies the current program. The authorized publisher catalog remains the only explicit event-to-source mapping. No full network inventory, inferred streaming-service alias or new feed source is bundled. Results are deduplicated, shown as unconfirmed channel candidates and require explicit selection; a selected unverified stream is titled with its real channel name, not the fixture. Missing metadata leaves the input blank and permits manual broadcast-name search. A separate general search remains available. Scheduled broadcaster names and channel search hits are not verified event mappings, proof of authorization or guarantees of coverage or playback. No provider configuration is required. P2P acknowledgment remains inline and saved locally. There is no separate discovery route, manual configuration, external subscription link or Game Pass button. If discovery yields no candidates, the panel offers Retry.

## Optional Ace Stream network discovery

Livestream includes Search live network. It uses the official local Ace Stream HTTP API on 127.0.0.1:6878, not a scraper or a third-party playlist. The app checks the documented get_version API and reuses an already running official engine. The ordinary interactive development launcher (`setupdesktop.ps1`) now prepares an experimental private portable runtime, without executing the vendor installer. After one-time acceptance of the vendor terms, it downloads the official 3.2.8 archive (~176 MiB), checks the pinned SHA-256, expected length and valid Authenticode publisher, bootstraps checksum-pinned official 7-Zip 26.06 without installing it, and extracts the complete engine tree and license into `%LOCALAPPDATA%\ismegg\dependencies\ace\portable-3.2.8`. The local configuration disables the bundled remote node monitoring flag. The client launches the extracted console executable on demand with dedicated state/cache directories and a requested 1 GiB cache limit. If no private runtime is present, an existing official installation is reused. The launcher checks the runtime layout and version, but cannot prove all native dependencies are available or that the engine works without registry setup. The vendor's bundled VC redistributable is not executed. A failed portable startup is reported rather than silently installing software. The detached process may remain running after exit. Tests and build/CI jobs do not download or redistribute this runtime. A standalone build on the same PC can use the prepared local cache; distribution of the extracted engine in a public isme.gg package is not implemented pending vendor terms and Windows compatibility review. Official references: https://docs.acestream.net/products/ and https://docs.acestream.net/developers/running-engine-desktop/. No publisher URL is needed for this search. Search result availability is reported by the engine, not verified rights or proof of playback.

The client reads grouped or flat results from /search, validates 40-character hexadecimal infohashes, and opens the selected permitted live broadcast through /ace/manifest.m3u8 with format=json. Only loopback session playback and control URLs are accepted, encrypted or non-live sessions are rejected, and the player attempts an explicit session stop on failure or exit. Existing media_kit playback is reused. General network search remains available independently of Watch. Watch also uses the restored discovery fallback when a trusted publisher mapping is unavailable. A search hit does not prove event coverage and is not automatically played. No populated sports mapping or public channel list is supplied. Use only broadcasts for which reception and peer redistribution are permitted.

References: https://docs.acestream.net/developers/search/ and https://docs.acestream.media/developers/start-playback/.

Mock tests cover grouped/flat search, deduplication, local session creation and stop, invalid or remote URLs, unsupported streams and unavailable engine. Real engine search and Windows playback require local integration testing.

## Local Ace media readiness

Both native Ace playback entry points use the same session startup path. After validating the existing unencrypted local session, the player checks that its HLS endpoint returns a playlist with media or variant references. Temporary HTTP responses, empty playlists, connection failures and timeouts are retried at most four times within a separate startup budget. Access-denied responses, redirects and malformed manifests fail immediately. The check requests only the validated loopback URL; it does not follow redirects, fetch media segments, create additional sessions or bypass access controls. Engine readiness, session creation, playlist readiness and native playback have separate diagnostic stages. The user sees the attempt count and safe HTTP status; no private session URL is included. Valid playlists are not proof of playable segments, and playback progress remains the final startup check. The existing manual search and recovery UI are unchanged.

## Cinematic Livestream Home and Search & Discover

Home contains five photo-led shortcuts (NBA, UFC, Football, Billiards, Formula 1), a live-event hero or neutral sports hero, bounded live/upcoming previews and an honest no-live state. Discover is a separate internal page with event keywords, sport, competition, date and status filters, idle sport browsing, and a separate live-channel results view using the existing Ace search and first-use P2P consent. Search covers loaded provider schedule windows, not an exhaustive historical index. Selecting a home poster opens the corresponding filtered Discover view. No Livestream favorites or bookmark UI; existing stored preferences and the main media library are untouched.

The five category photographs are remote Wikimedia Commons images with source and license credits in Settings > About & Support (sports_artwork.dart). They are illustrative historical photography, not current-event posters; the UI crops them with a dark overlay. Fixture cards and event-specific heroes use typography instead of cover artwork, with consistent Watch/Details actions. Other sport categories or failed image requests use a neutral fallback. Playback diagnostics are available in Settings > Playback. Discover uses the same labeled form-field pattern as the movie search, with responsive filter widths and scroll reset on page navigation. NBA and UFC image URLs returned HTTP 200 during development; Wikimedia rate-limited three subsequent image checks, so those images and Windows rendering remain unverified. No new playback engine or feed directory is introduced.

## Expanded sports schedules and broadcaster identity

The competition registry now includes 25 entries: the original NBA, Premier League, UFC and Formula 1; US NCAA men's and women's basketball and college football, NFL, WNBA, Champions League, La Liga, Serie A, Bundesliga, ONE, PFL, boxing, WPA pool, World Snooker, MLB, NHL, ATP, men's volleyball Nations League, MotoGP, NASCAR and PGA Tour. ESPN scoreboard adapters use per-competition namespaces and remain development-only behind the existing experimental flag. TheSportsDB entries use verified league IDs. WPA uses the official read-only iCalendar (https://wpapool.com/?mec-ical-feed=1) for tournament dates only, not match-level live status or broadcaster coverage. It does not infer live status from dates. ESPN-only competitions are hidden when experimental access is disabled. Provider data availability and terms must be reviewed before public deployment.

The catalog batches league requests in groups of four and caches expanded schedules for five minutes (pool for one hour). Broadcaster listings preserve the data provider, name, country (when provided), market (home/away/national, not a country), and optional exact TheSportsDB channel identity. The lookup is cached per exact event ID for five minutes. Upcoming event details expose available broadcaster labels; the current live-player overlay still displays the same metadata.

For trusted v2 JSON sources, an optional broadcasterKey of form thesportsdb-channel:123 identifies the exact listed channel. For v3 M3U entries, the corresponding optional attribute is broadcaster-key="thesportsdb-channel:123". These identifiers only prioritize feeds already explicitly mapped to the selected event by the publisher, never create a playable source from a channel name. The direct-manifest preference and all existing coverage-window, permission and protocol checks remain. Country information is informational; no regional access bypass is attempted. No populated sports feed directory is bundled. No changes to Ace discovery, playback engine or readiness checks.

## Broadcaster metadata and channel catalog (v3)

TheSportsDB's documented lookuptv.php?id=EVENT_ID supplies optional broadcaster names and territory labels for an exact TheSportsDB event. Existing experimental ESPN NBA scoreboard records may also supply broadcaster names. Those labels appear in the discovery overlay only when available; neither label is a media URL or a verified entitlement. The lookup runs separately from playback. Missing metadata does not stop Watch. The free lookup returned no TV records for the sampled NBA event on 2026-12-01.

A trusted publisher can now supply a v3 directory at the existing app-managed directory endpoint. Version 3 separates reusable channel entries (extended M3U text in channelCatalog) from event coverage (broadcasts records with channelIds). The catalog and schedule are fetched atomically from the same publisher HTTPS document. IDs are scoped to that document; there is no cross-publisher or fuzzy name matching. The same event identity, league, coverage window and expiry checks as v2 apply. There is no new user setting or playlist URL input.

Illustrative contract (not a playable sports feed):

```json
{
  "version": 3,
  "channelCatalog": "#EXTM3U\n#EXTINF:-1 tvg-id=\"community-sports\" native-playback=\"true\",Community Sports\nhttps://publisher.example/live.m3u8",
  "broadcasts": [{
    "contentId": "community-fixture",
    "eventKeys": ["thesportsdb:123"],
    "leagueId": "4387",
    "startsAt": "2026-12-01T11:00:00Z",
    "endsAt": "2026-12-01T14:00:00Z",
    "expiresAt": "2026-12-01T15:00:00Z",
    "nativePlayback": true,
    "channelIds": ["community-sports"]
  }]
}
```

Only entries with explicit native-playback="true" are accepted. The catalog supports HTTPS HLS/DASH and explicitly permitted Ace entries; the latter require peer-redistribution="true" on the entry and peerRedistribution=true on the schedule. Unsupported options, custom HTTP headers, missing IDs and malformed entries are ignored. Direct media manifests remain subject to the existing availability probe. Catalogs are bounded to 192 KiB, 500 entries and 12 sources per channel, inside the existing 256 KiB directory response limit. Publisher declarations are not independently verified rights or proof of current video content. No actual sports broadcaster or populated playlist is bundled. The existing Ace search and manual search remain separate fallbacks.

## Maintainer-side catalog build and verification

Use `python3 tools/build_live_catalog.py approved-inventory.json` to compile a rights-approved inventory into the existing v3 directory format. The command prints JSON to stdout only after validation succeeds; it does not deploy, crawl or fetch media. The input is a private maintainer document (version 1) with a nonempty channels array and broadcasts array. Channel records contain id, label, protocol, url (HLS/DASH) or infohash (Ace), nativePlayback=true, a public HTTPS authorizationReference, optional broadcasterKey, and peerRedistribution=true for Ace. Schedule records use the exact v3 event keys, leagueId, contentId, channelIds, UTC coverage timestamps, nativePlayback=true, authorizationReference and peerRedistribution=true where permitted. The builder requires all referenced channels to exist and rejects invalid event keys, expired coverage, duplicate sources, missing permission declarations, empty catalogs, over-limit payloads and credential-bearing/query URLs. Review the underlying permission and regional coverage separately: declarations and reference URLs are not proof of rights or playback availability. No unverified provider endpoint is compiled or published.

Run `PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s tools -p test_build_live_catalog.py -v` for synthetic contract tests. Host the generated document at the trusted publisher HTTPS endpoint and provision the maintainer's existing ISME_LIVE_DIRECTORIES build setting once. Subsequent changes at that endpoint are picked up by the existing directory refresh mechanism without client rebuilds. Do not deploy a synthetic directory to production. At the December 2 verification checkpoint, the SEBASTECH environment had no directory configured and the GitHub repository listed no Actions variables. Neither the Windows engine nor a populated authorized sports directory was available for end-to-end playback validation. If no publisher supplies permitted native feeds, switch source strategy rather than repeatedly changing the search keywords: consider official embeddable players for supported events or licensed native delivery APIs, respecting territory, authentication and provider rules.

## Independent publisher directories (v1 and v2)

The directory is a trusted publisher-operated HTTPS JSON document. The maintainer can provide up to eight public authorized endpoints with the build-time ISME_LIVE_DIRECTORIES value (comma-separated). The desktop UI does not read old manually saved publisher URLs, ask for content IDs or expose source configuration. Directories refresh automatically when Livestream opens and each minute while it is active. No verified default sports publisher is bundled; the schedule and general Ace Search still operate independently.

Preferred v2 contract (illustrative identifiers and URLs, not a working broadcast):

```json
{
  "version": 2,
  "broadcasts": [{
    "contentId": "community-match",
    "eventKeys": ["thesportsdb:123", "espn-nba:456"],
    "leagueId": "4387",
    "startsAt": "2026-12-01T11:00:00Z",
    "endsAt": "2026-12-01T14:00:00Z",
    "expiresAt": "2026-12-01T15:00:00Z",
    "nativePlayback": true,
    "sources": [{"label": "Primary", "protocol": "hls", "url": "https://publisher.example/live.m3u8"}]
  }]
}
```

The v2 coverage window is limited to two days. The selected fixture must be reported live, match the competition and one provider-qualified ID, and have a scheduled start within 30 minutes of the declared start. ESPN aliases are currently NBA-only. This is a publisher-supplied assertion, not independent verification of the video contents or redistribution rights. A v2 source can also use protocol ace, label, a 40-hex-character infohash and peerRedistribution=true instead of a manifest URL. That form is not accepted by legacy v1 or the direct HTTP probe. No populated authorized directory is bundled.

Legacy v1 contract (illustrative identifiers and URLs, not a working broadcast):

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
