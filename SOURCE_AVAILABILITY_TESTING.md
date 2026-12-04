# Source availability

Availability is advisory, not a playback guarantee. For authorized media, the
existing resolver checks only discovery metadata; no video transfer, decoder or
torrent session is started. Positive reported seed counts are not live peer
verification. The player remains responsible for actual playback readiness.

- Android TV: movie details and focused episode, without another DPAD target.
- Mobile: movie details and the resume/first aired episode, or Coming soon
  when the selected season only has upcoming episodes.
- Desktop: movie details and the preferred episode. An on-demand, bounded Java
  process reuses the native parser for metadata discovery.
- No poster scanning or episode-list fan-out; no external server.
- 300 ms debounce within the 5 s UI deadline, at most two in-flight lookups,
  150 cached entries. Positive cache 6 h, negative/limited 30 min, failures 2 min.
  Android handles discovery in a separate two-worker pool with no request queue.
- All providers must return valid empty compatible results to show unavailable.
  Partial errors, missing identity and timeouts remain unverified.
- The indicator shows Coming soon for a selected episode with a known future
  air date and skips discovery.
- Play stays enabled; mobile/desktop can retry the inline status, TV can reopen
  details after the cache expires. Navigating away cancels pending debounce and
  ignores late results; already-running native calls may complete.

Network-free verification: run Flutter tests in test/source_availability_test.dart,
the existing Android SourceProvidersTest, and desktop Maven SourceAvailabilityTest.
For a standalone JDK-only test, compile SourceProviders.java with
tools/SourceAvailabilityContractTest.java (package gg.isme.tv). The same contract
can be compiled with the desktop package name. Test Android TV DPAD focus and
mobile/Windows compact layouts on devices before releasing.
