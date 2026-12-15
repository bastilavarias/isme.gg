# Music browser: Brave network filtering preview

Scope: feature/addon-runtime only. Android mobile uses a dedicated non-exported native Activity containing a WebView. Flutter's signed add-on UI, its local origin, and provider navigation commands remain unchanged. Cinema, TV and desktop playback are not modified.

## Native implementation

The JNI library is built from Brave's actual adblock-rust source at immutable commit ca7f9f4a24a439da99e052b4e4041c45d87687f5 (v0.12.6, MPL-2.0). Source: https://github.com/brave/adblock-rust/tree/ca7f9f4a24a439da99e052b4e4041c45d87687f5. The original MPL text is included in the APK assets. No Brave browser binary or branding assets are bundled. A full dependency notice and license audit is required before public distribution.

The separate native WebView has a per-device persisted filtering toggle, a local count of matched requests, reload/back, and an explicit in-app YouTube fallback. No external browser intents, injected provider JavaScript, URL logging, or native bridges are exposed to provider pages. If the native library cannot load, filtering is disabled and the UI reports that fact; browsing remains available.

The matcher intercepts eligible third-party HTTPS GET subresources. It does not intercept main frames, range requests, obvious media files, or protected YouTube/Google service, delivery and advertising domains. It uses a small five-domain baseline list of general-purpose ad/tracker hosts; it does not remove YouTube ads or alter provider playback restrictions. Android WebView does not expose every request or resource type; the matcher uses the generic other type. No cosmetic filtering, resource replacements, full Brave Shields behavior, or scriptlets are included in this initial implementation.

## Independent configuration updates

The signed, checksum-verified add-on HTML may contain an inert script tag with type application/json and id isme-filter-rules whose content is a JSON array of simple domain blocking or exception rules. Max 256 rules / 16 KiB; both Dart and Java validate. Missing or malformed config falls back to the bundled defaults. The new host can use existing Music 0.0.4; a future signed package can change the rule list without an APK update. The native library itself requires an APK update. No remote filter list is fetched directly or executed. A new filter-only package is not published by this change.

## Build and validation

The Android development workflow builds the Rust library on Linux, runs matcher tests, cross-compiles for arm64-v8a, armeabi-v7a and x86_64 (NDK r28c API 28), then verifies all libraries inside the Windows-built debug APK. It archives the resolved Cargo.lock for review. Review and commit the exact lockfile before public release. Rust/Android tools are absent on SEBASTECH, so local Python checks do not establish native build success.

Device QA required: install exact debug artifact on an isolated emulator or same-signed test device, open the existing Music package, verify native filter availability, toggle persistence, browse/search and foreground playback with filtering on/off, back and pause/resume, provider restrictions unchanged, no external app launch, and independent rules config update. Validate JNI matching and third-party blocking against controlled test resources; a zero live counter is not proof of failure or of provider ad removal. Measure memory and APK size, and run Cinema regression. Do not claim E2E passed until observed.
