# Desktop Live lab — phase 2

Livestream is a regular destination in the existing Windows desktop application. The transport is experimental and uses public test broadcasts only. Android, torrent playback, watch history and existing published releases are unchanged.

## Windows development

With the repository's pinned Flutter and existing desktop prerequisites, run the normal launcher from the repository root:

```powershell
.\setupdesktop.ps1
```

The launcher reuses compatible Go or provisions a checksum-verified portable Go SDK, builds the Pion engine, and passes its path to Flutter. Use the usual `-Test` or `-Build` options; builds bundle the engine beside the application executable. No separate variant, switch or manual Go installation is required. A public release still requires separate approval.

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
