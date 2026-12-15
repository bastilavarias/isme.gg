# Music native catalog / host API 5

The Music add-on previously delegated browse/search to the YouTube Music WebView. API 5 removes that navigation from the normal Music flow. Both legacy signed packages and v0.0.6 send browse/search actions to a native Flutter catalog, with thumbnail, title, channel, explicit search, category shortcuts, direct track selection, bounded queue, and save-to-library. The provider browser is no longer called by the Music bridge. Playback remains the visible official IFrame API from API 4. No provider advertising, player restrictions or media delivery is altered.

## Client-only metadata

The zero-configuration source is the published YouTube Atom feeds for NoCopyrightSounds, Monstercat Uncaged, ABS-CBN Star Music, Wish 107.5, and Coldplay. These are recent uploads, not the full YouTube Music catalog, and may include non-song uploads. Feed requests go directly to www.youtube.com on-device; thumbnail URLs use validated video IDs on i.ytimg.com. Results are parsed with a bounded XML parser, deduplicated and cached for ten minutes. Partial feed failures and limited search scope are visible. No fake metadata, scraping of provider pages, remote proxy, or backend.

Optional full music-video keyword search uses the official YouTube Data API search.list with music category and embeddable filters. It requires a client-distributable YouTube Data API credential restricted to the installed app package/signing SHA-1 and API, supplied as YOUTUBE_DATA_API_KEY in local ignored android/metadata.properties or the development CI repository secret. There is no such credential configured at implementation time. Do not bundle a privileged or unrestricted key. Native code returns the credential and app identity only to trusted Flutter code, never to the package JavaScript. HTTPS requests use API key and app identity headers and do not follow redirects. API quota, restrictions, regional availability, and embed playback restrictions still apply. Full search is not the exact YouTube Music service catalog, and no API live search has been verified without a key.

## Delivery

Signed beta/v5 registry points to Music v0.0.6; keep API 1–4 registries unchanged. The original local storage origin and saved/recent keys are preserved. The signed UI has explicit native catalog save/recent callbacks; old packages retain legacy save support. The host APK update is needed once for the native catalog, not for subsequent signed HTML updates. Production main/version and cinema untouched.

Validation: mock HTTP tests for Atom parsing, bounded source, keyless filtering, direct official API search and quota fallback; JS tests for save/recent callbacks. Live feed HTTP and metadata verified from SEBASTECH for the initial three channels; real Android device playback and visual flow require the exact new preview artifact. Existing Brave JNI code remains isolated, and official embedded playback continues to show provider advertisements.
