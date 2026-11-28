# Desktop redesign: Hayase reference implementation

Canonical source: /home/sebastech/projects/references/isme.gg/hayase/
Read SCREENSHOT_INDEX.md and REDESIGN_BLUEPRINT.md there. The screenshots remain outside this Git repository.

## Mapping from captures to implementation

- Home: home/03-hero-settled.jpg, windowing/15-home-compact-hero.jpg and windowing/16-home-maximized.jpg. Fixed 48 logical-pixel icon rail overlaying Home artwork (rather than shrinking its canvas), near-black canvas, full-window art stage occupying roughly 80% of viewport height, catalog-provided title wordmarks with text fallback, split title/action and synopsis/genre groups, centered feature indicators, stable-width shelves. The 154×218 raster-inspired poster target and 28-pixel gap follow the observed 1602-wide and maximized captures; logical scaling still needs Windows verification. These are implementation choices, not measured Hayase CSS tokens.
- Shelves: home/01-first-load.jpg, home/04-shelves-lazy-loading.jpg and home/05-shelves-expanded-preview.jpg. Independently fetched movie and series shelves; static placeholders while loading; delayed overlay previews with artwork, synopsis and actions. Hover expansion is disabled when reduced motion is enabled; explicit preview remains accessible. No trailer autoplay without a verified source.
- Search: search/03-genres-multiselect.jpg, search/04-genre-selected-loading.jpg, search/06-shelf-view-more-filters.jpg and windowing/14-search-compact-grid.jpg. Responsive labeled filter grid, searchable multiselect, removable active filters, query refresh retaining the previous grid, shelf-specific filter presets. Filtering uses loaded catalog results, not a comprehensive global search index.
- Title: title/02-episodes-and-metadata.jpg and title/07-recommendations.jpg. Persistent rail, artwork and cover header, title metadata, compact action row, real episode/overview/related-title sections. Recommendations are based on genre overlap within the loaded catalog. No fabricated discussions, themes or relations.
- Overlay: title/08-official-trailer-opening.jpg and title/10-cover-lightbox.jpg. Blurred full-window artwork lightbox with outside-click and explicit close controls. Trailer video itself is not implemented because verified trailer playback URLs are not currently available in the desktop catalog.
- Onboarding: windowing/10-welcome-compact.jpg, windowing/02-storage-maximized.jpg, onboarding/13-stepper-back-to-storage.jpg. Isme mascot, blurred catalog wall, centered setup, revisit-able steps, anchored footer, scrollable body. Steps reflect actual desktop capabilities; no fictitious extension requirements or network tests. Saves completion and reduced-motion preference locally.
- Settings: settings/02-player-subtitle-previews.jpg and settings/06-theme-cards-dark.jpg. Persistent secondary categories and separate scrollable content; actual native-engine status, local file action and interface preference. No fake subtitle controls or external accounts.
- Native episode player: reference not yet captured. Existing media_kit player, libtorrent4j sidecar, cache budget, source switching and resume code remain unchanged.

## Verification required on Windows

Run the existing desktop launcher when authorized. Verify first-run at 851×741, Home at 1041×870 and maximized, Search filter combinations and stale-result handling, hover preview across shelf boundaries, keyboard traversal and dismissal, title tabs, lightbox, save persistence and settings. Check real artwork and authorized media. Then run analyzer and widget tests. Native compilation and visual verification are separate from these source changes.
