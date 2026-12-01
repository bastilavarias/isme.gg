# isme.gg project instructions

## Versioning
Only bump the public version with the owner's explicit approval of the exact version. Stay in the 0.x series until the owner approves 1.0.0. Keep Android versionCode strictly increasing, including when correcting a mistakenly published version. The approved correction is 0.2.1+21; do not reuse earlier version codes.

## Desktop UI reference — Hayase (SEBASTECH)
The owner's canonical firsthand reference pack is stored outside Git at
`/home/sebastech/projects/references/isme.gg/hayase/`.
The preserved ZIP is `/home/sebastech/projects/references/isme.gg/hayase-reference.zip`.
It contains 81 screenshots and five Markdown guides from the November 28, 2026 Windows exploration.
Read `SCREENSHOT_INDEX.md` and `REDESIGN_BLUEPRINT.md` first, then consult `DESIGN_SYSTEM.md`, `INTERACTIONS.md`, `EXPLORATION.md`, and the actual relevant images. If working off-server, request the reference pack rather than guessing its appearance.

The owner superseded the exact Hayase rail and sizing on 2026-11-29: design beyond Hayase with a labeled expanded desktop sidebar by default, optional collapse, larger readable content and artwork. Prioritize artwork-led Home, expandable poster previews, filter-led Search with in-place loading, stable title headers across tabs, and first-run onboarding with genuine prerequisites. Compare compact and maximized captures before selecting responsive behavior. The reference contains official trailer overlay and Player settings captures, not the native episode player; do not claim otherwise. Reuse observed interaction and layout patterns, not Hayase's logos, proprietary assets, or unsupported features. Keep isme.gg branding, mascot, catalog and functional playback intact. Desktop work belongs on the desktop branch; do not alter Android or trigger builds/releases without the owner's instruction. Do not commit the reference archive or screenshots to the application repository.

## Windows desktop development setup
The owner requires one setup even in development. The normal `setupdesktop.ps1` invocation must automatically prepare, fingerprint and validate the native engine before launching Flutter. Never require manual extraction of an engine artifact or a separate Java/Maven installation; reuse a valid local cache or automatically provision checksum-verified portable tools. Do not silently launch browse-only mode if engine setup fails. Preserve the bundled engine for portable end-user builds.

## Zero-configuration desktop experience (owner decision, 2026-12-01)
Desktop opens directly into Home. Never require viewers to enter TMDB/API keys, access tokens, publisher URLs, stream URLs, content IDs, or engine pairing codes. Resolve app-managed sources automatically, and show a clear unavailable state when none is confirmed; never invent a broadcast. Live-event Watch must open the player directly, without external subscription links. Prefer exact publisher-mapped feeds. If no mapping exists, preserve the existing in-player Ace Stream discovery and selection for permitted broadcasts; label unconfirmed coverage honestly. Do not remove this working fallback until a replacement is validated. Ordinary optional preferences (subtitles, accessibility, region, playback) and genuine consent/license notices remain. Windows development and CI reuse build-managed metadata credentials; only app-distributable read-only client values may be compiled, since client binaries are extractable. Never commit private/admin credentials or require users to provision them. Keep Android implementation unchanged unless separately authorized.

## Deferred Android playback parity (owner decision, 2026-11-29)
The owner confirmed desktop playback works and feels substantially faster than Android. Finish desktop first. After desktop completion, port the validated desktop playback pipeline to Android in a separate branch: evaluate media_kit/libmpv, authenticated local HTTP with verified-piece reads, and immediate decoder-managed startup without the extra adaptive startup hold. Benchmark identical authorized media and devices against the existing ExoPlayer/Native Direct baseline; preserve TV compatibility, source fallback, subtitles, audio, seeking, resume, wake lock and storage protection. Do not change Android now. The speed difference is an owner observation, not a controlled benchmark.


## Livestream presentation (owner decision, 2026-12-01)
Keep the Livestream home curated and live-first. Do not expose every supported competition as a wall of chips or render hundreds of upcoming cards by default. Feature a small set of sport categories, keep the wider metadata registry separate from presentation, and provide a bounded upcoming preview with explicit schedule navigation. When no events are reported live, show a compact, truthful empty state and preserve general live network browsing. Never manufacture live status or claim an unverified feed is playable. Preserve the existing working playback pipeline.

## Development pushes (owner decision, 2026-12-01)
For completed isme.gg implementation fixes and features, run the available validation, commit only the intended changes, and push to main automatically unless the owner explicitly requests otherwise. Report the commit, validation results and any unverified behavior. Never force-push or overwrite unrelated changes. This standing development push approval does not authorize public releases or version bumps.

## Public releases: mandatory What's New approval
Before preparing or publishing any new public release, ask the project owner what content and interactions should appear in that version's What's New modal. Do not assume that release notes are the modal copy or reuse an earlier release's widget without explicit approval. If the owner has already approved the exact content for that version in the current release work, do not ask again. Record the approved version-specific design in its release widget and register a unique builder in `lib/whats_new/whats_new_registry.dart` for the exact version+versionCode. Run `python3 tools/check_whats_new.py` and test the modal on mobile and TV, including persisted acknowledgment and actions. Do not publish a public release without explicit owner authorization.

The modal may contain custom widgets, text, images, buttons or configuration controls. Keep acknowledgment local to the installed version. Maintain the debug preview for emulator testing. Native Direct and Fast Startup are enabled by default per owner direction. Preserve explicit saved preferences, keep Legacy HTTP selectable, and do not overwrite playback choices in informational update dialogs.
