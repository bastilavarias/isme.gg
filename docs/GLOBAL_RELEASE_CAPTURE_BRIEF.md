# Global release — Codex capture and Facebook media brief

Approved app baseline: `50bfe1f` on `feature/global-release-integrated`. The website may be ahead of this commit; keep the application frozen. Owner approved the landing refresh and requested Facebook captures of trending movies, series and anime. Do not release, bump versions, merge to main, deploy Pages, or alter application code.

## Prompt for Windows Codex

You are working in `C:\Users\Sebastian Lavarias\Desktop\Projects\isme.gg`. Read AGENTS.md, this brief and GLOBAL_RELEASE_PLAN.md. Inspect the working tree before doing anything. Preserve existing local changes; use a separate worktree if necessary. Fetch and use the approved preview baseline or a later website-only commit with the same application code. Android preview CI artifact: https://github.com/bastilavarias/isme.gg/actions/runs/48679967561/artifacts/16471498771. Windows preview: https://github.com/bastilavarias/isme.gg/actions/runs/48679973318. Verify the exact installed build. Use the existing AVDs, ADB and Windows preview installer/setup; do not rebuild a different app merely to improve screenshots. Do not capture the user's real profiles, private history, notifications, file paths, IPs, tokens or account details. Use a fresh demo profile with fictional names and bundled avatars, not a reset of personal app data.

Use authentic UI only. Populate via the existing live metadata service, wait for images and focus state to settle, and select visually strong current titles from the app's actual worldwide weekly lists. For anime use the app's current anime/trending/popular collection; do not label a generic popular list as a verified ranking. Record title, canonical media ID/type, collection, content region, capture time PHT and app commit. Choose appropriate artwork licensed or permitted for promotional use; if rights are uncertain, use an authorized alternative and flag it. Metadata listings do not establish playback access. No unauthorized playback or downloads for a demonstration. Use authorized sample media (e.g. appropriately licensed Blender open movies, with attribution) for player, download and offline shots; confirm the actual feature works before depicting it. Do not fabricate progress, movie posters, rank, source availability, app UI or speed claims.

### A. Website product captures

Keep raw lossless PNG originals outside web/ in the local delivery folder. Crop only OS chrome or personal details; don't distort the app. Optimize website copies as WebP or existing PNG paths; preserve aspect ratios. Use ADB screencap for Android/TV and a clean full-size Windows capture. 1080×2400 phone (or original portrait ratio), 1920×1080 TV/desktop; no emulated frame if it obscures content.

| Shot | Required output / intended destination |
|---|---|
| Android TV Home: hero, real weekly movie/series ranks | web/assets/screenshots/tv-home.png |
| Android TV series details, season + episodes | web/assets/screenshots/tv-showcase.png |
| TV navigation demo, 8–15 seconds, silent, no private notifications | tv-hero.webm, tv-hero.mp4, tv-hero-poster.webp; regenerate legacy GIF if retained |
| Mobile Home with striking hero and rank row | mobile-home.png |
| Mobile title details with readable synopsis/episodes | mobile-details.png |
| Windows Home with real sidebar and global catalog | windows-home.webp |
| Authorized playback with actual subtitle/audio/quality controls | player-showcase.png |
| Offline manager with completed authorized download, plus real active transfer if possible | offline-mobile.webp; offline-windows.webp |
| Profile selector, 3–4 fictional profiles, clean avatar art | profiles-tv.webp; profiles-mobile.webp |
| Japan Home + regional Search category; global Home and Philippines comparison | regions-tv.webp; regions-search.webp |
| Platform discovery results (metadata only), e.g. Netflix Japan | platforms-mobile.webp |
| Five licensed editorial posters: movie, TV, anime, Pinoy, Korean | replace web/assets/posters/{movies,series,anime,pinoy,kdrama}.webp, update alt text to exact title |
| Social link preview with brand, real device screens and restrained tagline | web/assets/isme-global-preview.jpg, 1200×630 |

Capture at least one offline playback state without internet using an already completed authorized file. For TV, demonstrate streaming and profiles only: downloads are not supported. Preserve previous web assets until replacements are verified. Target webp 100–300 KB per screenshot where practical (up to 500 KB for legibility); optimized hero MP4/WebM each under 3–5 MB. No autoplay audio. Preserve reduced-motion behavior. Update dimensions, alt text, captions, cache-busting versions, Open Graph/Twitter/JSON-LD image references and the curated Pages allowlist in .github/workflows/deploy-website.yml (and any other curated release validation paths) when replacing or adding files. Replace the three editorial fallback figures marked data-capture=offline/profiles/regions with genuine figures (class feature-visual has-capture) and accurate captions. Do not introduce broken references while waiting for files.

### B. Facebook launch campaign — trending-first, actual screenshots

Take fresh captures immediately before the intended post date. This is an organic post pack, not a request to publish or automate social posting. Use the live worldwide weekly lists as the source of ranking; no fake claims such as "#1 on Netflix." Choose two or three compelling titles per category based on visual impact and freshness, avoid repeats, explicit artwork, unfinished releases masquerading as playable and spoilers. Include a mix of international and Filipino-interest content when the actual catalog warrants it. Keep originals and separate marketing compositions.

Deliver in a local untracked folder `release-media/facebook/`. Create eight 1080×1350 (4:5) feed graphics, plus optional 1080×1920 story/reel variants, and a 1200×630 link preview. The following is the desired photo sequence (not a claim that Facebook renders multi-photo posts in a fixed order):

01-launch-cover.jpg — "Your cinema. Your world." Real TV, phone and PC UI composition, brand and device support.
02-trending-movies.jpg — Actual weekly movie ranking screenshot + featured title, headline "Trending movies this week" only when verified.
03-trending-series.jpg — Actual weekly series list and a strong series details screen.
04-anime.jpg — Genuine anime discovery screen + title details; use "Explore anime" if rank provenance is not verified.
05-offline.jpg — Authorized completed download / offline playback on mobile or Windows, headline "Watch offline."
06-profiles.jpg — Profile selector with fictional names, headline "Who's watching?"
07-global.jpg — Global / Japan / Philippines catalog comparison (real selected labels), headline "A world of stories."
08-platforms-player.jpg — Platform discovery and authorized player controls; distinguish discovery from access.

Also export raw unframed screenshot alternatives: movie rank, series rank, anime catalog, selected title details and app player. Keep the actual interface large and readable (at least ~70% of canvas if possible); use black/ember (#ef7037), subtle background blur of licensed artwork, no heavy filters, no fake badges, minimal text outside screenshot, generous 64px safe margins. Use the isme.gg brand/logo, not platform logos as the campaign brand. Use English global copy, no claims of free paid-service access, guaranteed title availability, 4K or speed not verified. Suggested CTA: "Free app · Android · Android TV · Windows" and official website URL only after owner verifies the canonical URL. Never advertise preview artifact URLs publicly.

Provide one contact sheet for review, individual JPGs (high quality, sRGB) and raw PNGs. Include a concise manifest of source screenshot, dimensions, title/ID, collection/region, capture time, rights/credits, and caveats; flag missing assets rather than substituting simulated UI. No real user data.

### C. Acceptance and handoff

1. Test website at 320, 390, 768, 1280 and 1920px, dark/light, keyboard navigation, reduced motion; no overflow or cropped UI, official download controls and release feed still work.
2. Run Python website tests, asset validation against the curated staging build, node syntax checks, git diff --check. Keep existing fallback for any missing capture.
3. Return a report with file paths, dimensions, sizes, contact sheet, suggested featured titles (observed at capture), rights/attribution and any skipped shots. Commit only approved web assets/code and documentation to the feature branch; keep raw captures and Facebook pack outside public tracked web tree. Do not publish the app, website or posts. Do not alter app features, playback engine or version.
