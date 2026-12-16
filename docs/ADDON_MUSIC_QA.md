# Music functionality correction — API 11 / beta 0.0.12

Preserves the approved standalone shell, YouTube IDs, playlist data and stable storage origin. Search now uses the public YouTube video index when the optional configured official search is absent or unavailable, rather than silently limiting every search to five public channel feeds. It is a public video search, not a full official YouTube Music catalog API; channel feeds remain the home source and explicit error fallback.

## Validation
- A live Dart probe using the updated catalog returned six results for "uncle dags", including the artist's official video. This verifies the server search implementation, not Android behavior.
- The exact reported Ben Lepper track failed audio resolution with HTTP 403 on the previous probe. No access-control workaround, alternative provider, hidden video, or permission bypass was introduced. Native service error reporting now distinguishes denied access, missing audio, paid/restricted access, and timeouts. The main streaming/background playback requirement remains blocked until an authorized audio stream is available.
- Library changes commit only after successful local storage writes; duplicate entries are prevented, full collections are reported, and remove/rename/delete are independently tested. Existing storage keys and bounds are retained.
- Active queue insertion and autoplay settings are forwarded to the native service. Native Now Playing queries and toggles the saved state from the same local library.
- Node tests cover runtime reload, rename/delete/remove, storage errors, active queue bridge and existing UI behavior. These are mocked storage/bridge tests, not device-level persistence proof.
- Dependency lockfile is the resolved artifact from successful run 49720589618; Windows CI uses the enforced lockfile.

## Audio resolver follow-up (2026-12-17)
The independent Android QA run on Music 0.0.12 demonstrated working audio for some tracks, background/screen-off playback and persisted library edits. It also reproduced multiple 403s. The pinned library's manifest method validated the first representation (which can be a video) before exposing audio. The replacement validates only the selected direct audio representation from the same provider response, requires an OK playability status and matching ID, rejects protected/cipher-only representations, and does not retry or ignore selected-audio denial. It uses pinned internal APIs; upgrades require compatibility review.

Live SEBASTECH comparison: metadata and player-response requests returned 200 and playability was OK for all three IDs. Selected-audio HEAD returned 200 for Rick Astley (dQw4w9WgXcQ), 403 for Ben Lepper (JoWQUVvAoYE), and 403 for Queen (fJ9rUzIMcZQ). These are source validation results, not device playback results. The two actual audio-CDN denials remain unresolved. Do not describe this correction as universal streaming support.

Redacted IsmeMusic diagnostics identify track ID, stage, host category, HTTP method/status, and native player error codes, without signed URLs or response bodies. Mocked tests verify selected-audio-only validation, hard rejection of 403, mismatched IDs, protected formats and foreign hosts. Existing Music 0.0.12 package and library storage remain unchanged.

No change to Cinema, no app version bump, no production main merge. Android preview and emulator retest remain separate validation gates.
