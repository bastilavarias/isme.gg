# isme.gg — Global release implementation handoff

Date: 2026-12-10 (Asia/Manila)
Status: Owner accepted AOT preview b14d217 as the frozen playback baseline. P1-A LAN staging continues; final QA, catalog parity and public release are not approved yet.
Audience: next implementation agent, reviewer, and release owner.

## 0. Mandate and boundaries

Prepare isme.gg for international distribution without sacrificing its lightweight, client-only media playback architecture. Resolve wrong-media playback and quality-switch identity errors before adding global features. Keep the interface English-only. Make the catalog region-aware, not geographically restrictive. Add simple first-run local profile setup, bundled avatars, and a minimal playback loader.

- Actual application repository: /home/sebastech/projects/ismegg (Git).
- Prior planning notes: /home/sebastech/projects/isme.gg/GLOBAL_RELEASE_PLAN.md (separate, non-Git landing-page directory). This handoff consolidates those notes and the subsequent read-only investigations; use this document as the canonical implementation roadmap.
- Read AGENTS.md and applicable server handoff/instructions first. Respect repository documentation organization, development branch boundaries, explicit public-version approval and version-specific What's New approval.
- Investigation baseline: feature/piece-aware-scheduling, commit 9d6d594. Recheck branch, status, HEAD and latest main/released version before changes; do not assume this experimental branch is deployed. Preserve current work and use an approved branch or isolated worktree. Do not reset, overwrite, merge, or release the existing scheduling experiment implicitly.
- This document does not authorize coding, builds, commits, deployment, generation of avatars or a public release. When owner authorizes implementation, follow the phase gates below. No feature creep.
- Android phone/tablet, Android TV/Google TV, and Windows are in scope. Keep Android TV free of download UI/workers. Preserve existing playback engine, Direct/Fast Startup preferences, Legacy HTTP choice, subtitles/audio, seek/resume, next episode, background playback/PiP preferences, My List, downloads and updater. Use only authorized or synthetic media for testing and respect distribution/content rights.

## 1. P0 — Wrong-media playback and quality switching (first, release-blocking)

### Incident reports and verified code findings

Owner reports selecting The Odyssey (2026) and seeing an older Odyssey movie, and sometimes seeing a different movie after changing player quality. The exact affected file, candidate list, device, released version and logs were not captured; no device reproduction has been performed. These are related likely failure modes, not a confirmed single incident root cause.

Read-only findings at 9d6d594:
- lib/media_identity.dart: readyFor checks requested ID and native reported IMDb/episode identity. Native state may echo the request identity; it cannot independently prove actual video identity.
- lib/engine.dart: identifyMovie maps a TMDB movie to IMDb ID while retaining display metadata. Review mapping provenance, stale cache and contradictory metadata. comingSoonAt identifies known future dates/years; checkSourceAvailability sends ID/title but not expected release year.
- Android native MediaCatalog.java and desktop native MediaCatalog.java: movie candidate parsing uses title containment, without release-year validation in discovery. Availability also uses this parsing. Correctly formed provider ID requests do not prove all returned files match.
- Both native MediaFileIdentity.java implementations: conflictingYear only checks a normalized filename starting with the exact title followed immediately by a year. Unknown year, alternate naming, prefixes or other contradictory evidence can escape the guard.
- Both native TorrentEngine.java implementations validate selected-file/label year relatively late; the native state stores requested/resolved IMDb identity, not independently authenticated file identity.
- lib/mobile/mobile_details.dart and desktop/lib/title_page.dart: Coming Soon appears in availability indicator, but playback/download button enablement does not consistently depend on it. Audit TV, resume, direct entry and native boundaries too.
- lib/player_quality.dart: qualityCandidates groups rows by advertised quality and index; qualityOptions takes the first candidate of each known resolution. The menu does not independently check identity eligibility.
- lib/player.dart: chooseSource -> start -> attempt restarts a source for the same requested movie ID; sourceKey uses hash/file-index key where available. Native status sources can be adopted before readyFor validates the ready state. Investigate stale lists, generation races, fallback behavior and keys.
- desktop/lib/stream_player.dart: chooseQuality -> begin similarly sends requested identity and optional candidate key, then adopts native source rows before the ready-state identity check.
- Existing tests include test/media_identity_test.dart, test/playback_selection_test.dart, test/player_quality_test.dart, test/playback_recovery_test.dart, test/source_availability_test.dart and tools/SourceProvidersTest.java; desktop native tests under desktop/native-engine/src/test/. Extend existing suites rather than replacing them.

These findings explain how a mislabeled/incorrect candidate could survive checks and become a quality option. They do not establish that TMDB supplied an incorrect poster or that piece-aware scheduling caused the incident.

### Required implementation outcomes

- [ ] Reproduce using authorized/synthetic same-title/different-year media and mock discovery/status responses. If incident logs are available, record the original requested ID, expected title/year/type, session generation, source key and actual selected file identity; redact credentials and sensitive logs.
- [ ] Preserve canonical movie/series/episode identity through metadata mapping, UI, availability, playback, quality selection, automatic recovery, next-episode and offline download boundaries. Validate mapping provenance; reject conflicting identities. Do not equate a display label, an echoed request ID, advertised quality or a filename with proof of content identity.
- [ ] Fail closed when identity evidence is contradictory or insufficient; use a clear unavailable/unverified error. Do not silently substitute older titles or unrelated episodes. Treat legitimate alternate names, unknown metadata and ambiguous cases conservatively without inventing certainty.
- [ ] Enforce known future release/episode air-date gating at every relevant entry point, not only the Coming Soon badge; cover resume, direct action, downloads and native requests. Unknown dates must not imply future release or verified availability.
- [ ] Scope candidate lists and cache entries to canonical media and active session/generation; validate status identity before accepting candidate rows; do not let old lists leak into a new movie or episode. Reject stale/reordered/missing selections rather than silently using another candidate index.
- [ ] Quality menu and advanced source selection show only candidates eligible for the active title; automatic recovery obeys the same constraints. A resolution change can only change encoding/source of that same media, never its identity. Preserve current position and playback preferences on successful switch; safe failure if verification fails.
- [ ] Align availability badges, actual playback and downloads with the same identity policy. Do not claim source availability when identity is unverified.
- [ ] Add diagnostics/tests that distinguish catalog mapping, provider response mismatch, stale state, file identity, quality switch, and decoder issues. Do not log magnets, credentials or unnecessary viewing history.

### Acceptance gate P0

Synthetic fixtures: same title in two years; alternate/translated title; conflicting IDs/type/year; unknown and deceptive filename; incorrect provider metadata; incorrect file index; reordered/stale list; old status generation; same-title quality switch; invalid quality candidate; automatic recovery; upcoming movie; future episode; next episode; cached metadata migration. Run Android/TV/Windows suites and device smoke tests where available. Zero incorrect-media starts in the defined fixtures; invalid/ambiguous cases fail safely. Document any remaining uncertainty and actual device reproduction status. No downstream phase starts until owner reviews P0 evidence.

## 2. P1 — Dedicated metadata microservice

### Scope and architecture

Approved service name isme-metadata, under services/metadata. Go + Laravel-Go (Goravel, Gin HTTP driver), SQLite WAL, Docker on SEBASTECH. Keep existing pure-Go presence separate. Cloudflare deferred until public metadata access is approved. Service handles authorized metadata JSON only, never video files, streaming, transcoding or user profile storage.

Flow: device persisted cache -> Cloudflare edge cache -> metadata API -> SQLite/shared cache -> TMDB on miss/expiry. Posters/backdrops remain on the authorized image CDN where permitted. No new database infrastructure such as Redis/PostgreSQL unless measured need justifies it.

Existing docs/METADATA_CACHE.md describes Android SQLiteOpenHelper isme-metadata-v1.db, home cache/eviction, offline fallback and provider country default PH. Some credential/UI descriptions may be historical; inspect current code instead of assuming documentation is current. Audit lib/engine.dart, Android CatalogCache, HomeCatalog, PlatformCatalog, MediaCatalog, SeriesCatalog and WatchProviders, desktop metadata.dart/catalog.dart and associated tests. Keep useful client-side caches; distinguish catalog region from existing watch-provider country setting.

### Cache/API contract (proposed; finalize before implementation)

- [ ] Curated normalized endpoints (names illustrative): GET /v1/catalog/home?region=GLOBAL, /v1/catalog/regions, /v1/movies/{id}, /v1/tv/{id}, /v1/tv/{id}/seasons/{season}, /v1/search?q=..., /v1/genres. No arbitrary upstream URL/proxy or source/media-serving endpoint.
- [ ] English interface and English metadata (original title fallback). Canonical details shared by media type + ID + representation/version; region-specific provider information, release dates and catalogs have separate region-aware keys. Include all response-varying parameters (region, page, query, representation, schema version, etc.) in cache keys. Never cross-contaminate countries or movie/TV IDs.
- [ ] Global and regional homepage snapshots share title details where valid. Cache by region and schema/page; not per user/profile. Bound supported regions, query length, pagination, response size and cache cardinality. Search cache short-lived and bounded; no persistent user search history or unnecessary IP/query logging.
- [ ] Suggested TTLs (not verified policy): trending 30 min, homepage 1 h, regional discovery 2 h, upcoming 6 h, search 15 min, details 1–7 days depending on volatility, completed series/genres longer only if permitted. Refresh active regions on demand with jitter; cap stale retention per actual licensing terms. Do not mirror entire TMDB database. Preserve last-known-good data when a refresh fails.
- [ ] Server-side TMDB credentials from secrets/env, never logged or embedded anew in public app. Verify existing credential behavior and rotation needs. Validate TMDB API terms, cache/retention and redistribution permissions, attribution and commercial license if applicable before launch; previous assumptions about limits or cache terms are not guarantees.
- [ ] Coalesce concurrent cache misses; bounded upstream concurrency and token-bucket limit (initial proposed 10 rps, tune against actual permitted limits); honor 429 Retry-After, exponential backoff/jitter, timeouts, circuit breaking. Bound DB growth and eviction; configure storage and resource budgets; protect public endpoints from abuse.
- [ ] Explicit CDN JSON caching with correct query keys, cache-control and stale behavior; bypass private/error responses appropriately. Device starts from last successful snapshot when offline; no forced accounts, API-key prompts or GPS. Avoid cold-start stampedes.
- [ ] Health/metrics: latency percentiles, hit/miss, 429s, error rates, upstream RPS, disk/WAL size, memory/CPU and cache age. Define liveness/readiness, backup/restore, secret rotation, rollback and monitoring. Do not expose profile names or watch history.
- [ ] Load-test cold/warm caches and 1k/10k simulated-client scenarios with mocked upstream first. Distinguish DAU from concurrent requests; do not send a load test to TMDB. Test upstream outage, rate limit, region key isolation and CDN failure. Set measured targets after baseline; no unsupported 99% cache-hit or throughput claims.

### Acceptance gate P1-A

Contract tests, cache isolation/expiry, concurrency coalescing, failure/backoff, bounded storage, offline clients and approved rights/terms. Document measured host resource usage and rollback. No public deployment without separate authorization.

## 3. P1 — Global-first catalog and locale awareness

- [ ] English-only UI: no translation project or language picker in onboarding. Default metadata English; original title fallback where needed.
- [ ] On fresh install read OS locale country code (Flutter PlatformDispatcher locale); suggest region if supported; otherwise Global. Treat locale as a suggestion, not actual location. No GPS, IP geolocation or permission prompts. Manual preference persists; later OS changes must not silently override explicit choice.
- [ ] Provide Global and supported countries in a compact Home dropdown plus Settings. Initial market list pending owner approval; examples PH, US, GB, KR, JP, IN, ID, BR. Global is a catalog sentinel, not an ISO country sent blindly to TMDB.
- [ ] Global homepage includes Trending Worldwide, Popular Movies, Popular TV Series, New Releases and curated international collections. Preserve Filipino movies/series as PH collections; show region-relevant rows (e.g. Japanese cinema/anime, Korean drama, Indian cinema) where data supports them. Global search remains unrestricted; region changes catalog organization only, not a viewing restriction.
- [ ] Regional rows use supported discovery filters for country of origin/original language; do not call those local viewing rankings. Do not mislabel global popularity as a country's Top 10. Keep region-specific availability distinct from origin.
- [ ] Preserve My List, Continue Watching, search, genre navigation, focus/scroll, poster layout, availability and ongoing playback when region changes. Dedupe canonical IDs; handle pagination, missing artwork and empty collections without recycling unrelated content.
- [ ] Integrate with shared cache: Home changes region key, movie details remain reusable where region-independent. Persist local preference; prevent stale region responses from replacing the current catalog. Keep local caches for offline browsing and safe refresh.

Acceptance gate P1-B: fresh install OS region suggestion, unsupported region fallback, manual override persistence, regional catalog cache isolation, rapid switching, global search, focus/scroll and migration across all three platforms.

## 4. P2 — First-run onboarding and local profile

### User-approved experience

Fresh-install onboarding: welcome -> confirm suggested content region -> create local profile -> finish/Home. Two main steps (region, profile), welcome integrated if possible. English-only; no email/account, age, GPS or remote registration. The app works offline during setup.

- [ ] Profile creation: local display name (optional Guest default), avatar selection with sensible/random default, Skip option; persist local profile ID/name/avatar ID, region and onboarding completion flag. Validate/trim reasonable input; no secret or profile information sent to metadata API/analytics.
- [ ] Settings: edit name/avatar/region; onboarding reset only on deliberate user action. Existing users retain preferences, My List, watch progress, downloads and playback settings; no forced fresh-install wizard. Define idempotent migration from existing prefs.
- [ ] Android TV / Google TV: reuse the actual existing in-app Search keyboard for profile name creation/editing. Selecting name opens shared keyboard; keep remote D-pad focus, character entry, backspace, confirm/cancel, and focus restoration. No duplicate TV keyboard or system IME dependency for this field. Locate the current Search implementation before extracting/reusing it; preserve search behavior. Android mobile uses native IME; Windows standard keyboard input.
- [ ] Bundle original isme.gg avatars locally (inspiration: Isme and Latte / distinct mascot characters), or use licensed redistribution-compatible artwork. Optimized WebP/PNG or tested SVG; no avatar API, remote URLs or runtime AI generation. Asset pack works offline, consistent aspect ratio, recognizable selection state and reasonable package/memory cost. Final art style/count requires owner review.
- [ ] Proposed launch scope: one local profile with extensible data model; multiple local profiles not approved. If requested later, isolate history, My List, preferences and switching properly.
- [ ] Preserve existing brand typography/colors. TV large readable targets and directional focus, mobile touch, Windows keyboard/mouse. No generic template redesign.

Acceptance gate P2-A: fresh install, skip/default, offline, persist across restarts, upgrade migration, profile edits, keyboard cancel/back/confirm, TV remote-only flow, existing Search keyboard regression, avatars load from app bundle, no network profile data.

## 5. P2 — Simplify playback loading UI

Owner reference: supplied Netflix_LoadTime.gif in conversation (visual behavior reference, not an asset to copy). Create an original lightweight tapered circular rotation in existing isme.gg brand orange; do not use Netflix red or proprietary assets.

- [ ] Owner revision (2026-12-10): full-bleed pure black playback loading screen with exactly three centered elements in vertical order: (1) original lightweight orange animated tapered circular spinner, (2) concise description of the current playback phase, reusing the existing Android loadingCaption and Windows status messages where appropriate, (3) actual connected peer count (e.g. 12 peers connected). Keep existing descriptions for finding media, establishing a connection, preparing, checking, starting, buffering, retrying and closing. No white box, border, card, frame, outline, shadow, mascot, horizontal progress bar or percentage. Use readable restrained typography, with peer count visually secondary.
- [ ] Read actual connected peer telemetry (not advertised seeds or invented counts); neutral unavailable state if not reported. Keep number synchronized with the active generation, reset stale counts and avoid excessive UI rebuilds.
- [ ] Android phone, Android TV and Windows parity; cover slow startup and rebuffering as appropriate while preserving player interaction and existing full-screen/background/PiP behavior. Do not hide actionable error/retry/cancel states; normal loading is the minimal screen, errors are separate states.
- [ ] Use lightweight animation, lifecycle disposal, reduced-motion fallback, accessibility announcement without excessive chatter. No media engine/scheduler changes needed for visual feature. Retain actual timings/diagnostics internally.

Acceptance gate P2-B: visual screenshots/videos from all three platforms; spinner, current status description and actual connected peer count in that order; no white container, mascot, progress bar or percentage; accurate active-generation peer telemetry (singular/plural and unavailable state); low-end TV animation performance; slow start, recovery, exit/back, error, rebuffer, background and lifecycle smoke tests. UI only, preserve accepted b14d217 playback behavior.

## 6. P3 — Cross-platform QA and global release

### Test matrix and non-regression requirements

| Area | Android mobile | Android TV/Google TV | Windows |
|---|---|---|---|
| Wrong media, quality, recovery | required | required | required |
| Locale/region, English UI, global search | required | required | required |
| Fresh install/upgrade/offline profile | required | required | required |
| Name input | native IME | shared Search keyboard / D-pad | standard input |
| Avatar pack and loading animation | required | required | required |
| My List, history, subtitles/audio, seek/next | required | required | required |
| Downloads and background behavior | supported | downloads absent | supported |
| Low-end device performance | test | TCL/Hisense and available devices | test |
| Update/install/rollback | required | required | required |

- [ ] Recheck actual toolchain (DEVELOPMENT.md/toolchain.json, desktop/README.md). Run available Flutter analyzer/tests (root and desktop as appropriate), native Java tests, Python checks and relevant CI. Record exact commands, results, artifact versions and unrun checks. Server tooling may differ; use owner's Windows environment for APK/desktop/emulator/device QA if necessary. Do not claim passing tests that were not run.
- [ ] Verify no regression to Direct/Fast Startup, adaptive buffering/piece scheduling, manual Legacy HTTP, source selection, storage cleanup, background playback, download persistence, subtitle/audio selection, resume/next episode and updater. Authorized/synthetic playback fixtures only.
- [ ] Review TMDB/JustWatch attribution and terms, commercial licensing if applicable, avatar art licenses, content/distribution rights, privacy/local storage disclosures, security/abuse and CDN configuration.
- [ ] International English landing page, installation instructions, current screenshots, compatibility list, FAQ, privacy explanation, issue/support channel. Preserve Philippine audience; no unsupported claims.
- [ ] Prepare staging, monitoring, rollout/rollback plan, version-specific What's New, release notes and signed/verified artifacts where applicable. Owner must approve exact public version/versionCode and modal content before preparing/publishing release; run python3 tools/check_whats_new.py. Follow AGENTS.md release rules and explicit owner release authorization. No automatic publication.
- [ ] Prepare international announcement/community feedback only after release gate passes; review community distribution rules and support capacity.

## 7. Delivery sequence and approval gates

| Order | Priority | Deliverable | Gate |
|---|---|---|---|
| 1 | P0 | Reproduce/repair wrong-media and quality-switch identity bug | evidence review first |
| 2 | P1 | Metadata cache service and client integration | contract, load, rights, rollback |
| 3 | P1 | Global homepage, locale region and dropdown | cache/UX parity |
| 4 | P2 | Local onboarding/profile, bundled avatars, TV Search keyboard | migration and interaction |
| 5 | P2 | Minimal orange peer-count loader | visual and lifecycle QA |
| 6 | P3 | Full QA, landing page and international rollout | owner release approval |

For each authorized phase: inspect baseline -> state plan and assumptions -> implement narrowly -> run relevant tests -> report changed files, evidence, limitations and rollback -> obtain required owner approval for next phase. Prefer shared logic over divergent copies where practical, but do not refactor unrelated features. Do not jump ahead of P0.

## 8. Open decisions / blockers

- Exact Odyssey and quality-change incidents not reproduced; collect device/version/logs if available. Existing code weaknesses are confirmed, but causal diagnosis remains provisional.
- Source checkout investigated is a feature branch, not proven public release. Confirm branch/release baseline.
- TMDB terms/retention, actual rate limits, permitted redistribution and service credentials require verification. Proposed TTL, RPS, region list, API shape and Go framework are design starting points, not owner-approved final values.
- Initial region allowlist, catalog row ordering, avatar design/count, profile skip/default behavior and multi-profile scope require final review; single local profile is proposed.
- Device availability, server/Cloudflare quotas, resource budget and actual measured load targets are unresolved.
- Reference GIF is in conversation, not established as a file in Git; recreate original loading motion from described reference.
- Keep this document updated as phases are approved and evidence becomes available. The original handoff was read-only.

## 9. P0 implementation checkpoint — initial safeguards (2026-12-10)

Owner decisions: branch from 9d6d594, fail closed on insufficient identity evidence, attempt a bounded rollback to the previous eligible source/position after a quality switch fails, and use synthetic/authorized fixtures because incident logs are unavailable. Preserve the scheduler, verified-read, notification and cache-retirement paths.

Implemented in this checkpoint:
- Both native MediaCatalog/MediaFileIdentity/TorrentEngine implementations filter catalog movie candidates to matching title/year evidence and independently require corroborating selected-file metadata before ready. Wrong-year and unknown-year labels are rejected, including leading bracketed release-group prefixes; explicit user-provided magnet fixtures retain their separate path. This is conservative evidence, not proof of semantic content. Filtering currently occurs after the existing provider ranking/cap; aliases without enough evidence may be rejected, and alternate provider discovery is not expanded.
- Both native start APIs return the exact generation; both Flutter players check it before adopting status or rows and check resolved identity before accepting a list. Storage-error responses preserve the originating request identity without changing session retirement. Candidate snapshots additionally bind ID, resolved episode, title and year. Keyless noninitial rank selection is rejected.
- Shared quality menu captures stable keys and resolves them against the current list; missing/duplicate keys or changed resolution fail safely. Both players attempt one rollback to a previous still-listed source if a switch fails. Existing resume machinery is retained. Recovery treats identity/session failures as internal rather than trying unrelated candidates.
- Known future date protection added to Movie/episode construction, mobile and desktop detail/start paths, local API playback/offline/next entry points and desktop next episode handling. Android offline requests and desktop movie offline requests carry release date. Movie availability and offline candidate lookup use the same conservative title/year filter.
- Tests added to tools/MediaFileIdentityTest.java (Android CI), tools/SourceProvidersTest.java, desktop native LocalTorrentIntegrationTest and SourceAvailabilityTest, test/media_identity_test.dart and test/player_quality_test.dart. The pack fixture contains synthetic same-title files from two years with an explicitly wrong file index. No external media used.

Validation so far: Python discovery suite 22/22 passed during development; Java/Flutter and loopback tests require Windows CI (server lacks javac/flutter/dart). Original incident is not reproduced. Full P0 gate is NOT passed. Remaining: authoritative metadata mapping/cache provenance and alias evidence, strict episode candidate/file admission including alternate naming and deceptive tags, availability cache key migration, complete future-episode guard at all resume/offline/native routes (some legacy records lack air dates), rollback preference/position verification and automated integration coverage, full cross-platform real-device smoke and controlled performance benchmarks. No downstream phase or release.
Rollback: leave this branch and build the preserved feature/piece-aware-scheduling at 9d6d594; do not reset/force-push either branch or alter main. No schema migration to user library has been introduced in this checkpoint.

## 10. P0 follow-up — decoded movie runtime (2026-12-10)

Owner reported another wrong-version incident (expected about 180 minutes, observed about 60 minutes), then authorized a duration safeguard. Installed APK revision and original incident source are not confirmed. The preceding preview at 615e8a1 passed Android CI; Windows CI passed at e83912c. Runtime validation was absent from both players.

- Shared MediaIdentity parses explicit catalog duration formats and rejects decoded movie durations differing by more than max(15 minutes, 20% of expected). Known expected runtime with unknown decoded duration fails closed. For a 180-minute synthetic fixture, 60 minutes is rejected; 144–216 minutes is tolerated. This tolerance is a provisional engineering choice, not proof of identity or a guarantee about alternate cuts.
- Android Mobile/TV check the existing initialized decoder duration before seek, buffer hold, playback, or adoption. Windows checks after opening paused, before audio/subtitles, seek, play or adoption; only when a known expected runtime exists but decoder duration is zero, wait at most three seconds for the existing duration event and cancel the subscription.
- Android TMDB mapping now reads runtime, ID and release date together from canonical movie details; the v2 mapping cache is keyed by TMDB ID and validates returned identity and year. Missing IMDb runtime uses bounded Cinemeta movie-detail lookup and the existing bounded local metadata cache. Windows retains runtime from catalog rows and uses a bounded in-memory detail cache for missing runtime, checking exact IMDb/type and compatible year. No new dependency or metadata service.
- When the expected runtime is unavailable even after lookup, runtime is explicitly unverified and existing mandatory title/year/file/session checks remain in force; contradictory metadata fails closed. This avoids treating missing duration as a mismatch. Runtime is supplementary, and cannot identify same-length mislabeled content. Guard applies to catalog movie streaming (including quality changes), not episodes, explicit manual magnets, or offline transfers/playback. Those remain under existing P0 protections and require separate QA.
- A mismatch is classified as an internal identity failure; existing bounded quality rollback can restore the previous eligible source. Debug diagnostics report numeric expectedMs/actualMs and result, not media titles or source identifiers. No scheduler, cache retirement, read logic, native TorrentEngine or buffering changes in this follow-up. Cold metadata cache misses may add lookup latency; benchmark separately.
- Synthetic parser, 180-vs-60-minute mismatch, alternate-cut tolerance, unknown duration and error-classification tests in test/media_identity_test.dart; desktop catalog runtime parsing test in desktop/test/widget_test.dart. Local Python suite 22/22 and diff check passed; Java/Flutter runtime tests and preview device verification pending CI. Do not claim the original incident is fixed until tested. Rollback this follow-up by reverting its commit on this branch, or test prior preview 615e8a1; preserve 9d6d594 as benchmark baseline.

### Device evidence and investigation follow-up
- Android preview d6811bf, CI passed on Android and Windows. Owner log at 10:05 Manila shows expectedMs=10380000 (173 min), actualMs=5163456 (86 min 3.456 s), result=Movie runtime mismatch, category=internal; decoder rejected before adoption. Native ready 21.698 s; rejection logged at 22.285 s. This is evidence of rejection, not confirmation of the true identity of the video or of the upstream cause. The previous log had no runtime-check; it cannot establish which APK was running.
- Inspection: the returned request ID is not an independent content identifier; title/year and actual filename can be mislabeled. Verified torrent pieces establish byte integrity relative to the torrent, not correspondence to a catalog work. Runtime is corroborating evidence only. Same-duration wrong content remains possible. Authenticating arbitrary content would require an independently trusted content manifest/signature or equivalent provenance; none is available in the incident logs.
- Added debug-only identity-audit flags after same-generation readiness and before decoder adoption, with no titles, filenames, hashes, tokens or exact catalog IDs. Android reports runtime origin and guard scope; desktop reports runtime availability and scope. The tests now include the exact numeric discrepancy, the matching-label limitation, and a generated four-second decoder fixture with an intentionally incompatible feature-length runtime. Existing engine behavior, ranking, retry policy, and tolerances unchanged. No external media retrieval performed. New CI/fixture results must be verified before claiming further coverage.

- Follow-up: the latest Android device log confirms same-session request identity and label checks passed, catalog runtime 173 minutes and decoded duration 86 minutes 3.456 seconds; rejection before playback was consistent. No independent proof of the actual content or upstream cause. Android CI passed at a4965e5; desktop failed in LoopbackSeeder ephemeral listener setup, before decoder integration.
- Runtime-mismatched candidates are now quarantined by existing stable source key for the lifetime of the player. Retry cannot reopen that key, quality menus omit it, and stale menu selections cannot bypass the rejection. This does not identify a legitimate replacement, automatically search for one, persist viewing data, or change discovery/ranking of remaining eligible rows, native transport, or scheduling. Added a synthetic reordered-index regression test. Local Python suite and diff check passed; Flutter CI pending.

- Owner's next log from 11:35 Manila again rejected the same-duration 86-minute payload after approximately 22.11 s. The 004c166 Android and Windows builds passed. The prior quarantine fixed repeated selection within a player but not first-attempt recovery. Add bounded recovery only for a measured, known-duration mismatch associated with a unique, same-session candidate key: automatically move to another eligible, untried candidate from the existing snapshot within the existing three-source/four-minute budget. No automatic substitution for explicit manual selection or an in-progress quality switch. All candidates must pass the same identity and runtime guards before playback; stale sessions, ambiguous keys and other internal errors remain terminal. Log identity-recovery (indices, count and attempts only). No extra provider discovery, network query, scheduler/transport changes, tolerance changes or persistent viewing identifiers. The initial candidate can still be encountered after restarting; the improvement is bounded recovery, not guaranteed availability or persistent quarantine. Synthetic tests cover mismatched-to-compatible duration, exhausted budget, missing/ambiguous candidates and exact-selection behavior. Local Python suite 22/22 and diff check passed; Flutter and device validation pending.

### Positive Android recovery validation (2026-12-10, 12:31–12:32 Manila)
- Both Android and Windows CI passed for a6bc343. Owner reports correct movie scenes after seeking into the video. This is firsthand owner confirmation, not independent authentication of content or licensing.
- Device logs: two mismatches rejected before adoption at 14.177 s and 19.410 s, followed by successful third attempt. Expected duration 173 min; accepted decoded duration 176.783 min. Third-attempt native readiness 26.337 s, first observed frame 28.791 s, adaptive startup hold 0 ms. Overall elapsed from first attempt to first frame 63.388 s. Sustained playback reported stable. Subsequent seek-region read waited 7.024 s on missing data and 1 ms on disk I/O; one sampled rebuffer of 7.999 s recovered. This correlates with the owner's seek report; exact seek timing is not logged.
- Mark the reported Android wrong-media recovery scenario passed, not the entire P0 phase. No further engine or candidate policy changes in this documentation checkpoint. Runtime similarity remains only corroborating evidence, and the single device run does not establish general performance, Windows/TV device parity, quality-switch restoration, or full regression acceptance. No public release authorized.

### Startup latency follow-up (12:35 Manila)
- The observed 63.388 s includes 33.587 s in rejected attempts, about 1.01 s in explicit inter-attempt delay and 28.791 s in the final attempt. The adaptive startup hold was zero; the later 7.999 s rebuffer was dominated by missing-piece wait, not disk I/O. The aggregate resolvedMs also includes the serialized cache retirement barrier, so it cannot isolate resolver latency.
- Remove Android's fixed 500 ms transition pause only after a deterministic decoder rejection, which already awaits disposal; retain delay for other fault classes. Native stop/delete ownership barrier, decoder validation, existing attempt limits, scheduler, buffers and source selection are unchanged. The direct known savings are 500 ms per such transition; the test's two transitions imply about 1 s saved under identical conditions, not a measured benchmark.
- Both native engines expose separate candidateResolvedMs and retirementWaitMs per generation; existing resolvedMs meaning is preserved. Android logs totalStartupMs on first observed frame spanning all attempts in the load operation, and the debug panel displays it. Windows debug panel exposes native timing breakdown; no claim of a measured Windows latency improvement. Added pure transition-delay test and timing-contract assertions in the generated local decoder fixture. Local Python suite 22/22 and diff check passed; CI and device benchmark pending. No persistent source cache or provider changes.

### P0.1 — Performance parity preview
Owner authorized a separate performance preview from 39f2035. The official v0.5.4 release and prior debug APKs are not build-equivalent: release AOT versus debug, and only production signing environment has TMDB credentials. New Android-only isolated AOT preview application ID gg.isme.tv.flutter.preview, separate debug test signer, no release updater or public version/release changes. Protected production signing environment remains untouched; preview has no embedded credential. For matching metadata configuration use separately approved preview credential through existing local settings; verify rankings and cache state before comparisons. Numeric preview diagnostics are opt-in. Supplementary bounded movie runtime lookup may execute while independent native preparation is underway, but the result is awaited after same-session ready validation and before decoder initialization/adoption. Errors are retained, not treated as missing metadata; existing unknown-runtime policy, runtime tolerance, identity gates, quality selection and recovery are unchanged. No native scheduler, transport, source discovery, cache retirement or buffering changes. Test with synthetic/authorized fixtures and compare median startup on the same device, including metadata gate, first frame and failure cases. Local Python checks passed; actual AOT build and device validation must be confirmed separately. No production credentials, signer or published release accessed. The P1 metadata branch and server deployment are independent.

Owner accepted `b14d217` (`isme-aot-preview-b14d217.apk`) as the frozen playback baseline after the successful Windows-runner AOT build and favorable Android device observations. Device comparison was not controlled and catalog configuration remains incomplete. No further playback changes in the global catalog phases; full QA remains outstanding.

## 11. P1-A LAN staging checkpoint

Owner accepted the current playback baseline and authorized the independent Laravel-Go metadata service on SEBASTECH, Docker deployment and LAN testing; Cloudflare and client wiring deferred. Implementation lives under [services/metadata](../services/metadata/README.md). Go/Goravel routing with SQLite WAL, bounded cache and fixed metadata-only upstream endpoints. Initial fixture mode is explicitly labeled synthetic; live TMDB credentials and permissions have not been verified. Existing presence and playback code unchanged. Service at LAN port 18771 (18769 occupied), Docker default bridge because automatic address pools exhausted, non-root and bounded resources. Normal container compile timed out; fixture staging uses a host-built static binary with Dockerfile.local. Route contracts and mocked upstream tests passed; LAN health/readiness, Global MISS/HIT, PH isolation and persistence across recreation verified. Real upstream, full reproducible Docker build, performance/load testing, permissions, client integration, Cloudflare and release still pending.

### 12. P1 continuation from accepted AOT baseline

Merged the owner-approved b14d217 into feature/global-release-p1 at 37fc91d; resolved documentation-only conflict, verified player.dart, runtime_lookup.dart, Android native and Windows player/native engine byte-for-byte equal to b14d217 via git diff. Main, public version, server container and presence untouched.

- Added reproducible local fixture request-count test (services/metadata/load_test.go), 16 workers, nine regions, cold/warm batches of 1,000 and 10,000. The first run at -p 2 failed the 10,000 cold gate (6 non-success or unclassified responses inferred from 9,969 HIT + 25 MISS; the original invalid counter could double-count). Exact cause not captured; do not claim stability. Added separate error counters and reran twice with -p 1; all batches returned 200 with expected mode/schema/region. Latest full suite: 1k cold 974 HIT/26 MISS, p95 4.37 ms; 1k warm 1,000 HIT, p95 3.51 ms; 10k cold 9,976 HIT/24 MISS, p95 4.03 ms; 10k warm 10,000 HIT, p95 3.68 ms. In-process fixture handler, not live network throughput, concurrent DAU, container resource or TMDB measurements. No new upstream requests or deployment.
- Added shared Flutter CatalogRegion preference contract (separate from provider country, supported list matches service, locale suggestion, explicit choice persists). Added MetadataHome strict schema/region/mode/kind parser with per-shelf canonical dedupe, size bounds and fixture rejection by default. Unit tests for region preference, wrong/stale region, duplicate IDs across types, and fixture safety. These foundations are not yet wired into UI or playback; no user-visible changes or synthetic catalog shown. Flutter CI required.
- Next: verify live service permissions/credentials and reproducible Docker build, complete real contract/caching and load gates, then integrate catalog region UX and offline snapshots across platforms. Keep the existing client catalog fallback and no user API-key prompts; do not bypass production signing environment. P2 onboarding/avatars and loader remain pending, not approved for public release.

## 13. P2-A — local onboarding/profile implementation

Owner explicitly requested P2-A before live metadata integration. Implemented on isolated feature/global-release-p2a from 7693b57. Shared two-step Welcome/region and local profile wizard, optional name with Guest default, Skip, local random stable ID and completion/pending state. Four original offline code-drawn vector mascot drafts (Isme, Latte, Mocha, Milo); style/count pending owner visual approval. No network profile data, accounts, API key prompts, GPS or new dependencies. Existing Android upgrades identified by native install/upgrade status and legacy preferences; Windows by legacy preferences or existing SQLite library. Existing installs retain library and preferences and receive a default profile; interrupted first-time setup retains pending marker. Settings allow profile/name/avatar/catalog region editing and deliberate rerun of setup. Existing availability-country preference remains separate. Desktop uses ordinary keyboard, mobile native IME; TV uses the extracted existing Search grid and directional navigation with Done/Cancel and name-field focus restoration, no system IME for names. Search retains original explicit native-keyboard option and result focus. One profile only. Region preference is saved but actual regional Home data remains pending P1-B; no fixture data shown. No native engine, player, metadata server, presence, public version or release changes. Local Python tests 22/22, diff check and baseline comparison passed. Added Flutter unit/widget tests for persistence, skip, upgrade, TV entry/cancel and grid navigation; full Android AOT CI and Windows preview CI required, device and visual verification pending. Rollback by building the preserved b14d217 or P1 branch; do not clear local library. P2-B minimal loader remains separate.

### P2-A avatar revision and CI repair

Owner selected DiceBear instead of draft mascot art. Bundled 12 static PNGs from official DiceBear 11.2.0 CC0 Dogs, Cats and Pixel Art style definitions, 96x96 each, total 50,759 raw bytes. Fixed seed pack generated locally; no runtime API, no new Flutter package, no profile identifiers leave the device. Grouped picker displays four avatars at a time; existing four IDs preserved. License/reproduction record: [AVATAR_ASSETS.md](AVATAR_ASSETS.md). Renamed TV name key handler to avoid State.activate override reported by Android CI; added missing Windows Flutter unzip setup to desktop preview workflow. New tests validate asset IDs, group membership and PNG headers/dimensions. Actual device visuals and new Flutter CI remain pending; accepted playback baseline unchanged.
