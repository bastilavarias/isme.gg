# isme.gg v0.4.0 — Reliability and Offline Mode

Status: planning and integration branch. This is not a release note or an assertion that the work is complete. Consolidates the previous proposed v0.3.3 reliability update and v0.4.0 offline feature into one release. Base includes website/consumer-refresh (9b063ad); current published app is v0.3.2+24.

## P0 — Correct media identity

- Investigate poster/metadata mismatches separately from incorrect playback; trace identity through catalog, details, cache and playback.
- Use stable provider-qualified media identifiers, media type, release year and, for series, season/episode in metadata/cache identity.
- For authorized media, validate selected media identity rather than assuming equal titles refer to the same work. Handle remakes, localized titles, missing years and conflicting metadata; never silently play a known mismatch.
- Add deterministic regression fixtures for identical titles across years/types, stale caches and incorrect episode selection.

## P1 — Playback reliability and privacy

- Investigate startup delays with controlled authorized fixtures, measuring connection, buffering and decoder startup separately.
- Preserve existing Android TV remote navigation, subtitles, audio, seek, resume, fallback and wake-lock behavior. Do not introduce unsupported performance guarantees.
- Keep accurate peer IP visibility disclosure; local preferences do not imply anonymity.

## P1 — Website refresh

- Integrate consumer-first hero and copy, existing mobile/TV showcases, new Windows section, Built differently technical explanation and GitHub source link.
- Replace existing screenshots and hero demo with real current app captures when available. Add genuine Windows screenshot(s). Keep current branding and themes.
- Resolve Android/TV filename collision: the integrated website currently offers one universal APK. If separate platform buttons are retained, publish distinct aliases of the identical signed APK and verify their hashes, release feed and links; keep canonical isme.apk for existing updater compatibility. Do not modify published assets or publish a release during development.
- Validate production Pages artifact, download links and mobile/desktop layouts.

## P1 — Offline Mode (new feature)

Available on Android phones/tablets and Windows desktop only; Android TV remains streaming-only. No download button, tray, manager route or background download worker on TV.

- Download action next to Play on details for media the user is authorized to download, with an explicit local file destination/storage budget.
- Android: persistent compact tray above bottom navigation, expandable manager and Downloads entry. Windows: collapsible bottom-right tray and sidebar Downloads page.
- Queue, byte progress, speed, ETA where reliable, pause/resume/cancel, clear failure/retry states, deletion and offline playback.
- Preserve download records across app restart; verify file integrity and completion before marking available offline. Keep permanent user downloads separate from temporary streaming cache. Provide explicit storage management and prevent over-allocation.
- Mobile: Wi-Fi-only preference, clear background activity notification and OS-compliant cancellation/resumption. Desktop: clear behavior on app close/restart. Do not promise background operation until verified on real devices.
- Validate authorized local/test content, interrupted transfers, restart recovery, full disk, cancellation, offline playback, and TV exclusion. Preserve streaming functionality across platforms.

## Out of scope

Live TV remains experimental and isolated on its existing branch. No merge of the live streaming experiment, public version bump, release workflow dispatch, deployment or publication as part of this roadmap.

## Development implementation checkpoint

- Media identity: qualified IDs, type/year checks, external metadata validation, stale playback session rejection and explicit file-index handling are implemented. Ambiguous multi-video packages and explicit release-year contradictions are rejected rather than silently playing an arbitrary file. These checks cannot establish the content of a mislabeled file solely from its name.
- Offline Mode: Android mobile and Windows have an independent transfer session, download manager and tray, persisted queue, pause/resume/delete, local playback, storage limits and completed-file SHA-256 verification. Transfer uses existing authorized media workflow with explicit permission confirmation. TV has no offline UI and the native offline channel rejects TV.
- Current implementation limits: downloads continue while browsing within the app, not as an OS-level Android background service. Mobile suspends on backgrounding; restart requires manual resume. Wi-Fi-only checks occur during transfer, not via a verified native network binding. Windows requires the temporary cache and offline library to be on the same drive. Resume refuses a changed file fingerprint. The storage caps are 7 GiB per file and 20 GiB per library.
- Desktop playback diagnostics now read the native timing fields and report readiness, decoder-open and play-request durations. Comparative startup benchmarking remains unverified.
- Website copy, layout and refreshed mobile, TV and Windows captures are integrated in commit 6f8a6e8. The five main still images were compared with the supplied new-screen-captures.zip archive; existing optimized images and hero animation are retained. The archive has 20 images; not all are used on the landing page. Final visual acceptance remains pending. One universal Android APK avoids filename collisions.
- Android mobile quality defaults now use active network transport at title startup: cellular-only prefers the lowest known available resolution, Wi-Fi prefers 1080p, unknown connectivity retains the existing policy. The ordering remains stable for retries and manual source selection; a new title samples the network again. TV, Windows and offline downloads are unchanged. This is a quality preference, not adaptive bitrate or a mobile-data cap. Native tests and real-device verification remain pending. No builds or deployments without owner approval.
- Infinix installation investigation is deferred at owner request.
- Local Python tests pass; Flutter/native compilation and device playback validation require the development toolchain and CI. No public version bump or release is authorized by this checkpoint.

## Release gates

1. Root-cause and regression tests for P0 issues; measure playback reliability on authorized test fixtures.
2. Android mobile and TV runtime checks; Windows runtime checks including offline functionality.
3. Website build and visual testing; genuine capture assets; signed APK alias or single universal download decision verified.
4. Review the final change range, confirm version/versionCode and obtain owner approval of the exact What's New modal for v0.4.0. Prepare actual release notes only from completed verified changes.
5. Merge and publish only with separate approval.
