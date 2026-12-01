# isme.gg Desktop — cinematic milestone

Windows desktop source is integrated in main as a separate Flutter package; released Android TV and mobile clients remain untouched. Livestream is part of the regular desktop navigation; see [Live transport and testing](LIVE_LAB.md). This change is not a new verified release.

## Design

The desktop home prioritizes real, large-format artwork: a manually browsable featured title with restrained crossfades, readable synopsis, responsive poster shelves, Continue Watching, Filipino and Korean cinema snapshots, and My List. Movies, TV Series, Anime, K-Drama and Pinoy each have a responsive catalog grid and genre filters. Search and My List remain separate. Regional pages reuse bundled snapshots; Anime uses verified metadata for a curated fallback when TMDB is not configured. Poster controls use the shared dark/warm orange palette, reveal on hover or keyboard focus, and respect reduced motion. Selecting a title opens a full-page cinematic detail view, with season/episode navigation for series.

## Zero-configuration experience

Desktop opens directly into Home. No onboarding form, metadata token input, or manual source configuration is exposed. Optional accessibility, subtitle, region and playback preferences remain. The Windows launcher reuses the existing ignored Android metadata properties or CI-provided TMDB read credential, passes app-managed client configuration to the build via a temporary JSON file, and removes that file when the launcher exits. Public Windows builds require a distributable read-only client credential; compiled values are recoverable from client binaries and must not be private/admin secrets. Without metadata configuration, development previews still browse Cinemeta and bundled catalogs; regional subscription availability is omitted rather than fabricated. Trusted authorized broadcast directories may be set by the maintainer through ISME_LIVE_DIRECTORIES; users never enter them. The live runtime still needs separate production packaging verification. Genuine vendor terms and P2P consent remain.

## Playback

The Java sidecar ports the existing libtorrent4j 2.1.0-39 engine, storage budget and verified-piece reader. It runs as a child process on the local computer, binds only to 127.0.0.1 on an ephemeral port, and requires a fresh 256-bit token for control and byte ranges. The Flutter player uses media_kit with the private authenticated URL. The source picker, retry, mascot, per-episode resume and recent watch shelf are wired. Local video selection is no longer exposed in the desktop app. No hosted media relay or uploaded cache. Use media you are authorized to access; source availability is not guaranteed. The source resolver is shared in behavior with Android but copied for this milestone; future changes must reconcile the two implementations.

The sidecar is stopped when the player closes; the parent removes only its own session directory after process exit. Abrupt termination can leave an abandoned temporary directory. No automatic deletion of other sessions is attempted. The 7 GiB selected-file limit and native storage checks remain in place. No production rolling-cache claim.

## Windows development (do not run until build approved)

From the repository root, with pinned Flutter/Dart, Visual Studio C++ toolchain, JDK 21 and Maven:

- `.\setupdesktop.ps1` automatically prepares or validates the native torrent engine, builds the live engine using existing or checksum-verified portable Go, then launches the complete desktop app. No manual engine ZIP, Java, Maven or Go installation, or engine environment variable is required. The first run needs network access for any missing portable build tools and Maven dependencies; existing Flutter and Visual Studio prerequisites still apply.
- `.\setupdesktop.ps1 -Engine` forces a native-engine rebuild, then launches. Normally the launcher rebuilds only if engine source or preparation scripts changed, required files are missing, or the runtime handshake fails.
- `.\setupdesktop.ps1 -EngineOnly` prepares or validates the engine without launching Flutter (optional diagnostic/CI mode).
- `.\setupdesktop.ps1 -Test` runs Flutter analysis and widget tests; no public distribution.
- `.\setupdesktop.ps1 -Build` compiles/tests native and Flutter code, then copies native dependencies, the live engine and a jlink runtime into the release bundle.

Release directory: desktop/build/windows/x64/runner/Release/. Keep the entire folder together. The optional Inno Setup recipe in packaging/windows.iss is for a later explicitly authorized installer build; it has not been compiled or signed. The user should not need Flutter, Maven or Visual Studio to run a validated packaged bundle.

The desktop CI workflow runs only for an explicit desktop/build-* branch push or a supported manual dispatch; desktop/foundation changes no longer launch builds automatically. No public release.

## Linux and macOS (experimental)

`bash desktop/setup-unix.sh run|test|build` provisions a generated runner for the current OS, prepares the Maven sidecar and optionally bundles the Java runtime. Existing platform prerequisites must already be installed; the script does not install packages. Linux currently targets the x64 Flutter output layout. macOS sandbox behavior, JNI architecture, signing/notarization and native library loading remain unverified. Do not distribute unsigned or untested bundles.

## Validation before public release

- Compile the native engine, run range unit tests, run Flutter analyzer and widget tests, and verify runner and dependency lock reproducibility.
- On Windows, test resize, keyboard focus, hover/reduced motion, real artwork, navigation, saved titles, series/episode selection, collection navigation, and fullscreen.
- On authorized seeded test media, measure startup, verified range reads, seek, buffer, source switching, timeouts, progress persistence, cancellation, stale sessions, process exit and cache cleanup. Test authentication failures and native binaries.
- Verify portable bundle on a clean Windows machine without Java/Flutter/Visual Studio; test installer, licensing notices and required VC runtime.
- Validate Linux and macOS separately; macOS signing and entitlements need real-machine checks.

Still pending: production-grade desktop update channel and signing, release dependency lock, full Android catalog/provider metadata parity, episode auto-preparation, adaptive buffering, SQLite migration, robust crash recovery and all runtime/platform checks. No claim of production parity. Do not bump Android version or merge to main before desktop validation.
