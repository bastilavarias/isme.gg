# Music functionality correction — API 11 / beta 0.0.12

Preserves the approved standalone shell, YouTube IDs, playlist data and stable storage origin. Search now uses the public YouTube video index when the optional configured official search is absent or unavailable, rather than silently limiting every search to five public channel feeds. It is a public video search, not a full official YouTube Music catalog API; channel feeds remain the home source and explicit error fallback.

## Validation
- A live Dart probe using the updated catalog returned six results for "uncle dags", including the artist's official video. This verifies the server search implementation, not Android behavior.
- The exact reported Ben Lepper track failed audio resolution with HTTP 403 on the previous probe. No access-control workaround, alternative provider, hidden video, or permission bypass was introduced. Native service error reporting now distinguishes denied access, missing audio, paid/restricted access, and timeouts. The main streaming/background playback requirement remains blocked until an authorized audio stream is available.
- Library changes commit only after successful local storage writes; duplicate entries are prevented, full collections are reported, and remove/rename/delete are independently tested. Existing storage keys and bounds are retained.
- Active queue insertion and autoplay settings are forwarded to the native service. Native Now Playing queries and toggles the saved state from the same local library.
- Node tests cover runtime reload, rename/delete/remove, storage errors, active queue bridge and existing UI behavior. These are mocked storage/bridge tests, not device-level persistence proof.
- Dependency lockfile is the resolved artifact from successful run 49720589618; Windows CI uses the enforced lockfile.

No change to Cinema, no app version bump, no production main merge. The Android preview and physical-device test remain separate validation gates.
