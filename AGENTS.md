# isme.gg project instructions

## Documentation organization
Keep the repository root limited to README.md and AGENTS.md for Markdown documentation. Place new development guides, architecture notes, QA reports and roadmaps under `docs/` and link them from `docs/README.md`. Update existing documents rather than creating duplicate notes. Preserve release notes under `releases/` and component-specific documentation alongside its component. Update relative links whenever files move.

## Daily social content pipeline
For all daily social media discovery, verification, poster grids, screenshots, captions and Postiz work, follow [docs/DAILY_SOCIAL_PIPELINE.md](docs/DAILY_SOCIAL_PIPELINE.md) as the canonical cross-agent rule. Read the current main version before each run; do not publish before the owner enables the configured workflow.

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
Desktop opens directly into Home. Never require viewers to enter TMDB/API keys or access tokens. Ordinary optional preferences (subtitles, accessibility, region, playback) and genuine consent/license notices remain. Windows development and CI reuse build-managed metadata credentials; only app-distributable read-only client values may be compiled, since client binaries are extractable. Never commit private/admin credentials or require users to provision them. Keep Android implementation unchanged unless separately authorized.

## Deferred Android playback parity (owner decision, 2026-11-29)
The owner confirmed desktop playback works and feels substantially faster than Android. Finish desktop first. After desktop completion, port the validated desktop playback pipeline to Android in a separate branch: evaluate media_kit/libmpv, authenticated local HTTP with verified-piece reads, and immediate decoder-managed startup without the extra adaptive startup hold. Benchmark identical authorized media and devices against the existing ExoPlayer/Native Direct baseline; preserve TV compatibility, source fallback, subtitles, audio, seeking, resume, wake lock and storage protection. Do not change Android now. The speed difference is an owner observation, not a controlled benchmark.


## Offline download platform scope
Offline media downloads, batch downloads and background download services are supported only on Android mobile/tablet and Windows desktop. Do not expose download navigation, actions or workers on Android TV or Google TV; retain native and Dart platform guards. Audio preferences and ordinary streaming playback remain available on TV.

## Livestream isolation (owner decision, 2026-12-02)
Keep experimental desktop Livestream work on desktop/livestream-experiment, which preserves the original 35 commits through 55e8081. Do not reintroduce its UI, Go/Ace dependencies, source resolver or catalog tooling into main without explicit owner approval. Preserve the standard movie and series desktop experience on main.

## Development pushes (owner decision, 2026-12-01)
For completed isme.gg implementation fixes and features, run the available validation, commit only the intended changes, and push to main automatically unless the owner explicitly requests otherwise. Report the commit, validation results and any unverified behavior. Never force-push or overwrite unrelated changes. This standing development push approval does not authorize public releases or version bumps.

## Public releases: mandatory What's New approval
Before preparing or publishing any new public release, ask the project owner what content and interactions should appear in that version's What's New modal. Do not assume that release notes are the modal copy or reuse an earlier release's widget without explicit approval. If the owner has already approved the exact content for that version in the current release work, do not ask again. Record the approved version-specific design in its release widget and register a unique builder in `lib/whats_new/whats_new_registry.dart` for the exact version+versionCode. Run `python3 tools/check_whats_new.py` and test the modal on mobile and TV, including persisted acknowledgment and actions. Do not publish a public release without explicit owner authorization.

The modal may contain custom widgets, text, images, buttons or configuration controls. Keep acknowledgment local to the installed version. Maintain the debug preview for emulator testing. Native Direct and Fast Startup are enabled by default per owner direction. Preserve explicit saved preferences, keep Legacy HTTP selectable, and do not overwrite playback choices in informational update dialogs.
