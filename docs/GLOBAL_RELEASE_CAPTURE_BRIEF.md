# Global release — Codex capture and Facebook media brief

Approved app baseline: `50bfe1f` on `feature/global-release-integrated`. The website may be ahead of this commit; keep the application frozen. Owner approved the landing refresh and narrowed promotional captures to exactly two titles each in movies, series and anime to conserve Codex usage. No dedicated Pinoy or K-drama promotional captures. Existing regional app catalogs are unchanged. Do not release, bump versions, merge to main, deploy Pages, or alter application code.

## No-Codex capture workflow (Windows)

Run `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\capture-release.ps1` from the project root after opening the existing TV/mobile emulators and Windows app. The menu lists the six fixed title shots and supporting feature captures. Select the intended shot and ADB device, navigate manually, then confirm capture. For Windows, select the app process and bring the app to the foreground within five seconds; keep it maximized and unobstructed. Capture only demo profiles and authorized content. Press E to export or Q to quit. Reopen the menu to resume missing shots; use `-ExportOnly` to regenerate outputs without capturing. No AI agent, automatic UI navigation, or dependency download is required. Outputs are ignored by Git under `release-media/`: original PNGs, staged website JPEGs, Facebook JPEG drafts, contact sheet and capture manifest. Review images and record actual title/rights/build before sharing. Website JPEGs are review assets, not direct replacements for existing PNG/WebP references; final integration and optional WebP conversion occur after review. The script does not deploy, publish or change application files. Windows capture requires an unlocked interactive desktop; it can include overlays, so inspect all originals.

## Transferred capture review and private homepage build (2026-12-11)

Transferred manifest records 12/14 captures (all six selected title detail screens, three Home screens, profiles, Japan discovery and platforms). Offline and authorized player captures are missing; Facebook pack has six of eight requested graphics and link preview. Manifest marks canonical identity, installed commit and/or artwork rights pending; not publication-ready. Raw file checksums and declared dimensions verified during build. Use `python3 -B tools/build_global_homepage_preview.py` on SEBASTECH (requires ImageMagick and authenticated GitHub CLI). It generates ignored `release-media/homepage-preview/` and `release-media/isme-global-homepage-preview.zip`, keeps originals and backs up any earlier generated site. The private site replaces legacy hero demo with actual three-device screenshots, shows the six selected titles in three categories, adds real profile/region/platform images and uses supplied social link-preview draft. It retains the earlier licensed Tears of Steel player screenshot and honest offline illustration until suitable new captures exist. Current official release feed remains v0.5.4; no preview APK links, app version changes or public deployment. It marks the preview noindex and preserves all public site sources/assets; no pending artwork, diagnostics or private raw files are committed. Serve only over an authenticated SSH port forward to the preview root, not a public tunnel. Full publication requires owner review and clearance of images, then promotion to web/ and curated Pages allowlist changes. Browser smoke screenshots at 1280x900 and 390x844 reviewed; remaining widths, light theme and keyboard QA pending. Existing Python regression suite 24/24, local reference validation and JS syntax checks passed.

### Hero revision after owner review

Owner rejected the three-device hero grid and requested restoration of the animated TV demo. The private homepage now keeps the original authentic 13.25-second TV recording, WebM/MP4 fallback, motion preference and play/pause controls. A restrained amber glow and three text/icon device links replace the screenshot collage; new mobile, TV and Windows screenshots remain in their own sections. The old demo shows an earlier build, not a newly recorded animation. Private preview rebuilt and served on the existing LAN service at 192.168.1.109:8765; both video files return HTTP 200. Python suite 25/25 including a hero regression test; asset and JS syntax checks passed. Reduced-motion mobile browser capture succeeded; autoplay browser screenshot attempt timed out, so live playback remains for owner verification. No new captures, public deployment, app changes or version bump.

### Hero distillation — Impeccable (2026-12-11)

Owner rejected the busy hero. Primary task: choose the official installer for the visitor's device. Preserve the existing brand and authentic animated TV demo. Removed the eyebrow, repeated promises, decorative screenshot wall, glow, redundant device links, and entrance animations in the hero. Keep headline, one plain sentence, two platform download actions, and one recorded demo with motion controls. Move version, package sizes, compatibility and release links into native expandable download details below the demo; move private-review notice to footer, retain noindex and the anti-resale message. Impeccable 4.13.8 installed globally for Codex and Claude under server account's ~/.agents/skills and ~/.claude/skills; no automatic hooks installed. Loaded its context, distill, audit and craft-floor references. Bundled static detector on generated HTML/CSS reported one cramped-padding warning on the edge-to-edge video wrapper; intentional media framing, not a padded text container. No automatic finding waiver or unrelated redesign. Rendered 1440x900 and 390x844 reduced-motion screenshots reviewed; local asset check, JS syntax and 25 Python tests passed. Full browser interaction and contrast certification not performed. Private LAN preview rebuilt; public site and app unchanged.

### Below-hero distillation and supplemental review captures (2026-12-11)

Owner approved the Impeccable audit direction and requested newer player screenshots. Private build now uses compact editorial catalog, three benefit statements, three feature stories, an unboxed platform logo grid, consolidated device section, updated player and six FAQ questions. Removed eight major and six content-group rules, keeping functional FAQ separators. Hero remains unchanged. All 12 registered captures remain accessible; Spider-Man and Breaking Bad are under More catalog screenshots. Added optimized review-only assets from diagnostics/player-tv-controls-user-review.png (Attack on Titan S3 E7 with visible player controls) and diagnostics/offline-mobile-user-review.png (download confirmation, not a completed download). Neither supplemental asset is registered as a verified authorized-media capture; artwork/content permissions remain pending, and the manifest and Facebook outputs are unchanged. The private preview is not public-release ready. Before the final small heading/measure fix, full loaded renders measured 6024px desktop and 6481px mobile versus 11380/12258 previously (about 47% shorter). Browser checks at 320, 390, 768 and 1440px found no horizontal overflow or missing images, release feed loaded, catalog disclosure and light theme toggle worked. Impeccable rendered desktop detector returned no findings after the heading/measure fix; earlier static video wrapper warning was intentional. 26 Python tests and local asset reference checks passed. No public deploy, app changes, version bump, or Codex use.

### Interactive motion pass (2026-12-11)

Owner requested animations after approving the distilled homepage. Preserve the single recorded TV hero, compact layout and no decorative dividers. Preview-only native CSS/JS adds selective one-time media reveals (430ms), pointer-specific screenshot zoom feedback (240ms), disclosure opening feedback (220ms) and an accessible native screenshot inspector (340ms). Screenshot URLs remain direct-link fallbacks without JS; Escape, close button and focus return are supported. Hero pauses while outside viewport, tab hidden or inspector open and preserves manual pause. Reduced motion suppresses nonessential animation and automatic hero playback. No animation libraries or new media. Impeccable Animate and craft-floor guidance applied. Browser checks on 1440, 390 and 320px passed inspector, Escape/focus restoration, catalog/FAQ disclosure, theme toggle, overflow and hero behavior. Impeccable frame sampling identified abrupt dialog entrance; softened dialog and backdrop, then disabled backdrop animation explicitly under reduced motion. Normal v2 and reduced v3 motion recordings both report zero findings (340ms and 0ms respectively); no independent subagent review or physical-device frame-rate testing. 26 Python tests and asset checks passed. LAN preview only; app/public site/rights status unchanged.

### Device layout refinement (2026-12-11)

Owner rejected the previous portrait-left, stacked-landscape-right composition. Impeccable Layout and craft-floor guidance applied in-thread: one compact three-device lineup on wide screens, natural image proportions with aligned bottom edges and titles, tablet phone row plus two equal landscape columns, and mobile single-column landscape previews with a compact phone/copy pair. Retained all original captures, screenshot inspector, anchor IDs and motion behavior; removed redundant phone caption. Browser geometry verified at 320, 390, 601, 768, 861, 1024, 1440 and 1728px, no horizontal overflow, desktop labels and screenshot bottoms aligned. Desktop section 627px at 1440px. Dark/light desktop and tablet/mobile dark screenshots reviewed. Layout detector at 1440px returned no findings; 26 regression tests and asset checks passed. No independent subagent or physical-device review. Private LAN preview only.

## Prompt for Windows Codex

You are working in `C:\Users\Sebastian Lavarias\Desktop\Projects\isme.gg`. Read AGENTS.md, this brief and GLOBAL_RELEASE_PLAN.md. Inspect the working tree before doing anything. Preserve existing local changes; use a separate worktree if necessary. Fetch and use the approved preview baseline or a later website-only commit with the same application code. Android preview CI artifact: https://github.com/bastilavarias/isme.gg/actions/runs/48679967561/artifacts/16471498771. Windows preview: https://github.com/bastilavarias/isme.gg/actions/runs/48679973318. Verify the exact installed build. Use the existing AVDs, ADB and Windows preview installer/setup; do not rebuild a different app merely to improve screenshots. Do not capture the user's real profiles, private history, notifications, file paths, IPs, tokens or account details. Use a fresh demo profile with fictional names and bundled avatars, not a reset of personal app data.

Use authentic UI only. Populate via the existing live metadata service, wait for images and focus state to settle, and use the fixed six-title shortlist below. Do not spend tokens researching extra titles. Older favorites are not necessarily trending; do not label them as such. Natural catalog shelves may contain other titles, but do not make dedicated captures for them. Record title, canonical media ID/type, collection, content region, capture time PHT and app commit. Choose appropriate artwork licensed or permitted for promotional use; if rights are uncertain, use an authorized alternative and flag it. Metadata listings do not establish playback access. No unauthorized playback or downloads for a demonstration. Use authorized sample media (e.g. appropriately licensed Blender open movies, with attribution) for player, download and offline shots; confirm the actual feature works before depicting it. Do not fabricate progress, movie posters, rank, source availability, app UI or speed claims.

### Locked promotional title shortlist

| Category | Title | Exact metadata identity |
|---|---|---|
| Movies | Spider-Man: Brand New Day (2026) | tmdb:movie:969681 |
| Movies | The Odyssey (2026) | tmdb:movie:1368337 |
| Series | Breaking Bad (2008) | tmdb:tv:1396 |
| Series | Mr. Robot (2015) | tmdb:tv:62560 |
| Anime | Fool Night (2026) | tmdb:tv:326247 |
| Anime | Attack on Titan (2013) | tmdb:tv:1429 |

Mr. Robot is the selected option for the dark cinematic visual direction; Silicon Valley (tmdb:tv:60573) is a substitution only if the owner requests it, not an additional capture. Catalog lookup on Dec 11, 2026 returned separate Fool Night movie (1870732) and TV (326247) records; choose the TV record, verify it is actually the intended anime with correct artwork and episodes, and skip/flag discrepancies instead of substituting a title. The six titles are for browsing/details artwork only, not evidence of playable availability. Use one authorized sample for both playback and offline feature demos.

### A. Website product captures

Capture one strong detail screen per shortlisted title; reuse the same raw images across website and social graphics. Limit the main capture pass to these six title screens, a genuine Home screen per device, one profile selector, one download-manager capture, one regional Search capture, one platform-discovery capture and one authorized player capture. Reuse these for all layouts. Existing TV demo may remain if recording a new one is costly; extra orientations and story variants are optional, not mandatory.

Keep raw lossless PNG originals outside web/ in the local delivery folder. Crop only OS chrome or personal details; don't distort the app. Optimize website copies as WebP or existing PNG paths; preserve aspect ratios. Use ADB screencap for Android/TV and a clean full-size Windows capture. 1080×2400 phone (or original portrait ratio), 1920×1080 TV/desktop; no emulated frame if it obscures content.

| Shot | Required output / intended destination |
|---|---|
| Android TV Home: hero, real weekly movie/series ranks | web/assets/screenshots/tv-home.png |
| Android TV series details, Breaking Bad, season + episodes | web/assets/screenshots/tv-showcase.png |
| TV navigation demo, 8–15 seconds, silent, no private notifications | tv-hero.webm, tv-hero.mp4, tv-hero-poster.webp; regenerate legacy GIF if retained |
| Mobile Home with Spider-Man featured if naturally available, or its details screen plus actual rank row | mobile-home.png |
| Mobile title details: Fool Night or Attack on Titan with readable synopsis/episodes | mobile-details.png |
| Windows Home with real sidebar and global catalog; Mr. Robot detail if needed | windows-home.webp |
| Authorized playback with actual subtitle/audio/quality controls | player-showcase.png |
| One offline manager with completed authorized download (mobile OR Windows) | offline-mobile.webp or offline-windows.webp |
| One profile selector, 3–4 fictional profiles, clean avatar art | profiles-tv.webp or profiles-mobile.webp |
| Japan regional Search category; reuse existing global Home capture | regions-search.webp |
| Platform discovery results (metadata only), e.g. Netflix Japan | platforms-mobile.webp |
| Three licensed editorial posters from the six-title shortlist: movie, TV, anime | replace web/assets/posters/{movies,series,anime}.webp, update exact alt text; reduce promotional poster wall and category cards to these three categories and adjust layout responsively. Keep regional discovery feature copy. |
| Social link preview with brand, real device screens and restrained tagline | web/assets/isme-global-preview.jpg, 1200×630 |

Capture at least one offline playback state without internet using an already completed authorized file. For TV, demonstrate streaming and profiles only: downloads are not supported. Preserve previous web assets until replacements are verified. Target webp 100–300 KB per screenshot where practical (up to 500 KB for legibility); optimized hero MP4/WebM each under 3–5 MB. No autoplay audio. Preserve reduced-motion behavior. Update dimensions, alt text, captions, cache-busting versions, Open Graph/Twitter/JSON-LD image references and the curated Pages allowlist in .github/workflows/deploy-website.yml (and any other curated release validation paths) when replacing or adding files. Replace the three editorial fallback figures marked data-capture=offline/profiles/regions with genuine figures (class feature-visual has-capture) and accurate captions. Do not introduce broken references while waiting for files.

### B. Facebook launch campaign — trending-first, actual screenshots

Take fresh captures of the fixed six titles above. This is an organic post pack, not a request to publish. Reuse website captures instead of taking new screenshots for each social graphic. Only call a visible ranking trending if the live weekly shelf establishes it. Avoid spoilers and explicit artwork. No dedicated Pinoy or Korean titles.

Deliver in a local untracked folder `release-media/facebook/`. Create eight 1080×1350 (4:5) feed graphics, plus optional 1080×1920 story/reel variants, and a 1200×630 link preview. The following is the desired photo sequence (not a claim that Facebook renders multi-photo posts in a fixed order):

01-launch-cover.jpg — "Your cinema. Your world." Real TV, phone and PC UI composition, brand and device support.
02-movies.jpg — Spider-Man: Brand New Day + The Odyssey, headline "Movie night, reimagined."
03-series.jpg — Breaking Bad + Mr. Robot, headline "Your next binge."
04-anime.jpg — Fool Night + Attack on Titan, headline "Explore anime."
05-offline.jpg — Authorized completed download / offline playback on mobile or Windows, headline "Watch offline."
06-profiles.jpg — Profile selector with fictional names, headline "Who's watching?"
07-global.jpg — Global Home / Japan Search comparison (reuse website captures), headline "A world of stories."
08-platforms-player.jpg — Platform discovery and authorized player controls; distinguish discovery from access.

Export the already captured raw unframed screenshots, not a second capture pass. Keep the actual interface large and readable (at least ~70% of canvas if possible); use black/ember (#ef7037), subtle background blur of licensed artwork, no heavy filters, no fake badges, minimal text outside screenshot, generous 64px safe margins. Use the isme.gg brand/logo, not platform logos as the campaign brand. Use English global copy, no claims of free paid-service access, guaranteed title availability, 4K or speed not verified. Suggested CTA: "Free app · Android · Android TV · Windows" and official website URL only after owner verifies the canonical URL. Never advertise preview artifact URLs publicly.

Provide one contact sheet for review, individual JPGs (high quality, sRGB) and raw PNGs. Include a concise manifest of source screenshot, dimensions, title/ID, collection/region, capture time, rights/credits, and caveats; flag missing assets rather than substituting simulated UI. No real user data.

### C. Acceptance and handoff

1. Test website at 320, 390, 768, 1280 and 1920px, dark/light, keyboard navigation, reduced motion; no overflow or cropped UI, official download controls and release feed still work.
2. Run Python website tests, asset validation against the curated staging build, node syntax checks, git diff --check. Keep existing fallback for any missing capture.
3. Return a report with file paths, dimensions, sizes, contact sheet, confirmation of the six exact featured titles, rights/attribution and any skipped shots. Commit only approved web assets/code and documentation to the feature branch; keep raw captures and Facebook pack outside public tracked web tree. Do not publish the app, website or posts. Do not alter app features, playback engine or version.
