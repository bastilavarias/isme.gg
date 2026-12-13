# Add-on runtime private beta

Branch: feature/addon-runtime. Core remains v0.6.1+42; no public APK release or version bump.

Android mobile only in this first implementation. Add-ons replaces the My List bottom tab; saved titles remain accessible in the overflow menu. Cinema playback and offline downloads are not changed. TV and desktop are deliberately unchanged pending runtime validation.

The private isme-addons repository builds deterministic, single-entry STORE ZIP packages. The public isme-addons-dist repository provides a beta registry and versioned package URLs. The host verifies Ed25519 over the registry payload, exact release URL, version, size and SHA-256, and opens the single index.html in memory in a WebView. No filesystem extraction or privileged JS bridge. The only channel is readiness; the fixture's CSP denies external requests. This is not a general third-party-code sandbox.

Installed packages use app-private storage with an active/pending state. Checks occur on mobile startup and when opening the manager; no first-install auto-download. Pending packages activate only when opened and reporting ready. A failed or interrupted trial is rejected; the previous active package remains available. A readiness signal is not proof of correct playback; process-level recovery and security require real-device testing.

Current Music UI plays locally synthesized test tones. No third-party catalog, playlists, native audio session, background playback, lock-screen media controls, or profile library yet. No production music source is selected.

QA: test/addon_package_test.dart and existing mobile navigation tests. Run flutter pub get, flutter analyze, flutter test and a real Android preview build. Verify install, open, update to a second signed ZIP without changing the APK hash, reject tampered ZIP/registry, rollback failed trial, and check old movie/series navigation and playback. Validate Windows and TV separately before release.

Private signing key must never be committed or distributed; compile only the beta public key. Cross-repository automatic publishing requires a dedicated scoped credential and protected signing environment. Do not put those secrets in a client.
