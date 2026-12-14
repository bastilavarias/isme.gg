# Music beta 0.0.4 / Host API 3

The musxph distribution repository provides no provider source. This implementation replaces the API 2 external Android ACTION_VIEW handoff with a dedicated in-app provider WebView. All browse/search/mood actions load official YouTube Music pages; pasted links load the visible YouTube embed. If the mobile provider page is unavailable, the user can explicitly select the ordinary YouTube website inside the same app. No external application launch, user-agent spoofing, DOM injection, ad filtering, or background audio extraction. Provider site controls remain intact. No backend or API credentials.

The signed API 3 registry is beta/v3/registry.json. The API 1 and 2 registries remain on their existing versions; API 3 recognizes valid cached API 1 and 2 packages, preserving the stable local library origin. The custom add-on UI still contains local saved links and recently opened tracks. Search results are rendered by the provider itself, not custom native result cards.

Device QA required: search, browse, select a track, foreground playback, return to add-on, lifecycle stop, library persistence, and verify that intent:// navigation cannot launch another app. Google account sign-in and all provider functionality are not guaranteed in an embedded browser. No changes to cinema playback or production releases.
