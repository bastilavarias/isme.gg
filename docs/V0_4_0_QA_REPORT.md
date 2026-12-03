# isme.gg v0.4.0 QA

The [progress ledger](V0_4_0_QA_PROGRESS.md) records verification after the interrupted session, including fresh build and test results.

## Acceptance status

Tested the release checkpoint `7ce3be2c75f21fadec008730838ebfb856530d17` and the stabilization changes in this branch. The branch is ready for scoped owner acceptance of the verified flows. Carrier behavior, provider-backed download completion and the remaining device checks are still acceptance gates.

The Windows checkout on `main` kept its existing edits. QA used a separate release worktree, an Android test user on each emulator and a temporary Windows app profile. The debug version remained `0.3.2+24`. There was no production deployment or public release.

## Environment and automated checks

Windows x64 with Flutter 3.50.1, Dart 3.14.0, Java 21, Gradle 9.5.0, AGP 9.3.1, Kotlin 2.4.20 and Android SDK/Build Tools 36/36.0.0. Android targets were API 36 x86_64 AVDs `ismegg_Mobile_API_36` (1080×2400) and `ismegg_TV_API_36` (1920×1080). The Windows runner was exercised in compact and wide layouts. ADB listed the two emulators and no physical Android phone.

| Check | Status | Evidence |
| --- | --- | --- |
| Shared Android debug APK | PASS | Built with the pinned Windows launcher. Installed on Mobile and TV. |
| Windows debug runner and native setup | PASS | The existing setup script prepared and validated the native engine, built the runner and launched the app. |
| Android and desktop Flutter analysis | PASS | No analyzer errors or warnings with `--no-fatal-infos`. Informational SDK deprecations remain. |
| Root Flutter suite | PASS | 138 tests. |
| Desktop Flutter suite | PASS | 35 tests. |
| Python suite and What's New check | PASS | 20 Python tests. Separate What's New check validated `0.3.2+24`. |
| Android native Java tests | PASS | Four programs passed. Storage budget, startup piece window, source providers and mobile quality. |
| Windows native Maven tests | PASS | Nine tests, including generated indexed and multi-video torrent fixtures. |
| Windows on-device decoder integration | PASS | One integration test. Real loopback torrent, seek, audio and subtitle switching, verified byte-range transfer and independent engine shutdown. |
| Website, JS syntax and patch whitespace | PASS | Curated Pages artifact, both themes and all requested viewports, plus JavaScript syntax and `git diff --check`. |

## Runtime acceptance matrix

| Area | Status | Verified level and limits |
| --- | --- | --- |
| Media identity and artwork | PASS | Automated fixtures for contradictory IMDb/TMDB IDs, remakes, mismatched types and years, numeric titles, explicit conflicting artwork IDs and stale sessions. Android Mobile and Windows opened separate results for the 1982 and 2011 versions of *The Thing* and retained the selected year and artwork. Opaque art URLs provide no independent identity evidence. |
| Native selection and stale streams | PASS | Windows local torrent fixtures rejected a wrong episode at an explicit index, an invalid index and a multi-video package with no index. The correct explicit file and valid single-file data worked. The old stream URL was rejected after changing episodes. Android Java fixtures covered the shared filename rules. |
| Mobile network preference | PASS | Real emulator connectivity and native startup policy agreed on Wi-Fi, cellular and no active transport. A retry after moving from Wi-Fi to cellular retained the original Wi-Fi policy. A fresh start used cellular. Real provider ranking was exercised through generated provider-response fixtures, including 360p, file-size ties, 480p fallback, unknown quality and a 1080p Wi-Fi preference ahead of 4K. |
| Actual carrier playback | BLOCKED | No physical phone or Philippine carrier connection was available. Emulator transport and local fixture throughput do not measure carrier P2P reliability. |
| Mobile Downloads entry and permission | PASS | The movie details screen placed Download beside Play. The series permission dialog identified the selected series and episode, and the Downloads manager rendered in portrait and landscape. |
| Mobile file playback with radios off | PASS | The normal app played the generated local fixture after an emulator reboot with no active default network. Progression, pause and scrub were visible in the player. QA placed the completed file and its digest in the isolated test profile. |
| Android independent offline transfer | PASS | A test entry point fed the generated torrent to the real authenticated offline worker. It transferred 12,385,743 bytes, verified the offline digest and left the separate streaming session ready when the worker stopped. This exercised native byte ranges and persistence without a public provider. |
| Windows offline UI and local video | PASS | Real Windows app showed the Downloads sidebar and permission dialog. Cancel left the manager empty. The staged, verified file decoded locally without a torrent child. A same-size corruption was rejected and the generated file was deleted via Downloads. A mapped temporary drive produced the storage message and the movie catalog remained usable. |
| Offline lifecycle and storage | PASS | Automated checks covered intact restart/resume, changed and corrupted partial files, completed-file digest rejection, duplicate jobs, Wi-Fi loss, queue limit, per-file and library caps, simulated storage exhaustion and linked-path rejection. Simulated budgets did not allocate multi-gigabyte files. |
| Real provider-backed offline downloads | NOT TESTED | A controlled native transfer and a staged-file UI check are separate validations. Full provider-backed completion, raw storage exhaustion, prolonged interruption and retry through the normal entry points still need manual coverage. |
| Wi-Fi-only download gate | PASS | The normal Android app held a synthetic paused job on cellular and with no default network. Disabling Wi-Fi-only persisted to the on-device manifest and let the test job reach the native start check. The synthetic job intentionally had no provider mapping. |
| Real Wi-Fi-only transfer during network loss | NOT TESTED | The range test verified that bytes received after Wi-Fi changed were not appended. The app checks connectivity and does not bind the in-flight request to Wi-Fi. Device-level traffic during a disconnect remains unmeasured. |
| Android TV streaming-only | PASS | Home and series details had no download actions, navigation or tray. The actual native offline channel returned `OFFLINE` from the TV test entry point. |
| Android TV playback and renderer recovery | PASS | Generated fixture reproduced a black picture with a moving timeline. Logged video-output errors now trigger the existing bounded same-source Compatibility retry. The corrected run rendered the test pattern and advanced in Native Direct with Fast Startup. |
| Android TV 20-minute wake-lock run | PASS | The display stayed awake over 1,207 seconds, with the same process and emulator stay-on disabled. The final capture shows the generated fixture at 20:36. See the [progress ledger](V0_4_0_QA_PROGRESS.md) for evidence and scope. |
| Manual playback and browsing coverage | NOT TESTED | Android external and embedded subtitle switching, alternate audio switching, source swaps under playback, player resume across device restart, dynamic artwork refresh and multidirectional TV remote focus still need broader device coverage. Automated tests cover parts of these behaviors. |

## Playback and resource measurements

| Run | Observation |
| --- | --- |
| Android mobile generated torrent, Native Cinema | Native ready at 7,175 ms, initialization at 9,445 ms and first observed time advancement at 11,499 ms. The output-surface signal was 9,495 ms. The Android renderer can emit that signal when its surface is sized, so it is not a measured first visible frame. |
| Android TV generated torrent, recovered via Compatibility | The first attempt reached native readiness at 5,616 ms and then surfaced a renderer error. The second attempt reached native readiness at 8,090 ms, decoder initialization at 9,723 ms and first observed time advancement at 11,758 ms relative to that attempt. The screen capture showed the visible test pattern shortly afterward. |
| Windows generated torrent | Native ready at 784 ms and decoder metadata at 834 ms from the start of their respective phases. The test observed 500 ms of progress 687 ms after the play request from a paused seek. |
| Mobile simultaneous stream and offline worker | The generated transfer completed in 13,793 ms. Sampled Android process PSS was 281,425 KiB at baseline and 314,236 KiB during overlap. Sampled process CPU reached 145% on the emulator's per-core scale. The worker cache reached 12,124 KiB, returned to 16 KiB after shutdown and left the completed output intact. |

These are controlled local runs using generated media. The first advance is a watchdog observation, the Windows observations were made on a much shorter native fixture, and there is no apples-to-apples cold/warm comparison with the published version. No performance gain or carrier throughput conclusion is drawn from them.

## Defects and corrections

| Severity | Finding | Correction and evidence |
| --- | --- | --- |
| P0 | Invalid Dart syntax in the Offline Mode channel blocked APK compilation and four root test files. | Replaced the malformed null fallback with an explicit null check. Debug builds and both Flutter suites ran afterward. |
| P0 | A provider's explicit file index could select a file tagged as a different episode. | Both native engines reject an explicit contradictory filename tag. The Windows torrent regression changed from `ready` to rejection and verified the correct index and episode still work. Untagged and ambiguous compound labels remain uncertain. |
| P0 | A corrupted partial file could be appended and then blessed with a new final hash. | Resume compares the existing prefix with native-verified ranges before appending. Both corruption and intact resume regressions pass. |
| P0 | A linked partial path could write to an unrelated file. | The offline manager rejects linked storage paths before opening them. A Windows filesystem regression proved the original write and now verifies the unrelated file stays untouched. |
| P1 | A failed manifest write could change the Wi-Fi setting or leave a failed job queued only in memory. | Restore the prior setting and job state on failed writes, and display persistence failure from Downloads. |
| P1 | Native Cinema could show black on the TV emulator while playback time advanced. | Route libmpv video-output errors through the existing bounded Compatibility fallback. A real emulator rerun produced visible frames in Native Direct. |
| P2 | Windows silently hid Downloads when the store was unusable. | Keep the Downloads entry accessible with a storage error while browsing continues. Simulated cross-drive paths are rejected by the same volume check. |
| P2 | Paused jobs with no known length showed an animated progress bar. | Show indeterminate progress only while preparing or downloading. Preserve a determinate progress bar when a partial byte count is known. |

The expected test failures used to reproduce defects were rerun after correction. The Windows decoder rerun reproduced an unbound fixture listener. A controlled probe reproduced the bind failure on a reserved Windows UDP port. The test seeder now retries with a fresh ephemeral port. The forced-failure probe, the native suite, and two consecutive decoder integration runs passed after the fix. Android AVDs also needed a cold restart after a stale debug app process prevented a relaunch.

## Website

The local artifact used the workflow's explicit allowlist and a fresh published feed generated with the repository feed builder. The latest entry was v0.3.2 with nine history entries, one Android APK and the Windows installer. Chromium checks covered 360×800, 390×844, 768×1024, 1366×768 and 1920×1080 with both themes explicitly selected. Hero autoplay, pause, the reduced-motion poster, click-to-play and MP4 fallback worked. Device navigation, compatibility, source and download links, release notes and history were checked without local request failures or console errors. The showcase screenshots and deployment settings were retained.

## Local evidence

Screenshots, shared fixture generation, test outputs and redacted device logs are in the workstation evidence folder `qa-v0.4.0`. Generated binaries, the local feed, media and debug connection information are outside Git.
