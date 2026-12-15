# Music mobile design — owner-approved direction, API 6

Approved December 2026: Spotify-inspired mobile screen family, isme.gg orange branding, artwork-first layout and compact typography. Use this direction for subsequent Music work. Do not copy third-party logos or present invented artwork as official album covers.

## Visual system

- #121212 base, #282828 cards, #FF9B53 accent, readable white titles and muted secondary text.
- Compact 16-unit gutters, square thumbnail artwork, restrained 5–8-unit corner rounding, horizontal shelves and two-column listening shortcuts.
- Original geometric sunrise/mountain, equalizer and orbital-line art in colored genre tiles and missing-art placeholders. Use verified video thumbnails for actual releases. Liked Songs uses a warm purple heart gradient; playlist covers are 2x2 mosaics of their tracks.
- Three persistent tabs (Home, Search, Library), a last-opened track bar above them, small in-context menus and compact settings. Avoid promotional hero panels, excessive explanatory text, oversized cards or empty dividers.
- Last-opened bar is paused/reopen, not hidden playback. A visible official YouTube embed remains at least 200 units high; native player gradient and controls sit outside it. Queue panel keeps the embed visible. No change to YouTube advertisements or restrictions.

## Screen implementation

Signed Music 0.0.7 HTML package contains Home, Search, Search Results, Category, Library, Liked Songs, Playlist Details, Artist/Channel Details, Release Details, Settings. The native Flutter host contains Now Playing and an upcoming-queue panel. Settings include real autoplay preference, clear recent searches, local playlists, update check and privacy information. Local playlist create/rename/delete, add/reorder/remove tracks, library filter/sort/grid, track menus, local follows, recent searches and last-opened track are persisted; existing saved/recent storage keys and local origin are preserved.

Search and Home catalog use a bounded request/reply bridge in the signed local page. Network requests remain in trusted host code; no remote scripts, embedded frames, API credentials, arbitrary URLs or provider website redirects in the signed package. Only the fixed i.ytimg.com image host is allowed by the CSP. Catalog IDs are validated. Legacy signed packages still use their existing native catalog route. API 6 beta registry is isolated from API 1–5. New API 6 host is necessary once; subsequent compatible UI updates remain independent.

Provider metadata currently has video title, channel, category and publication date. Artist pages use real channel identity and available tracks, not verified artist credits; album-shaped screen uses a clearly labeled music-video release, not invented album membership or tracklists. Global catalog search still requires the optional restricted Data API key; public-channel search is finite. Categories without matching metadata may be empty. No account, sync, backend, Spotify catalog, or full album API added.

Native playback retains generation guards, visible foreground transport, and teardown. Queue permits reorder/remove/clear upcoming tracks without replacing current player, shuffle upcoming and repeat current, honors autoplay on completion, and updates local last-opened history. A real embed and physical-device playback test remain required.

## Verification

Use npm test, signed package build/sign and ZIP verification, existing Python regressions, Flutter analysis/tests and Android preview CI. Compare actual emulator screenshots against the approved design boards before claiming visual parity. Do not merge production main or publish an app release without separate owner approval.
