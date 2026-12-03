# isme.gg v0.4.0 QA progress

## Checkpoint recovery — 2026-12-03 (Asia/Manila)

- Active worktree: `%USERPROFILE%/Desktop/Projects/isme.gg-v040-showcase`, branch `release/v0.4.0`. HEAD and the locally recorded remote-tracking branch both point to `7ce3be2c75f21fadec008730838ebfb856530d17`.
- The interrupted session left 18 staged files (544 insertions, 28 deletions), including [the QA report](V0_4_0_QA_REPORT.md), the [roadmap](../V0_4_0_ROADMAP.md), and Android and Windows stabilization changes. No unstaged tracked edits, untracked files or staged whitespace errors were present at recovery. The separate `main` checkout had unrelated edits.
- Local evidence folder: `%USERPROFILE%/Documents/ChatGPT/isme.gg/qa-v0.4.0`. The repository report documents the original test scope and fixture conditions.
- Build artifacts recovered: Android `build/app/outputs/flutter-apk/app-debug.apk`, saved `validated-app-debug.apk`, Windows `desktop/build/windows/x64/runner/Debug/ismegg_desktop.exe` and its runtime files, the curated `site/isme.gg` preview, plus three Android QA harness APKs. The debug builds are distinct from release packaging and signed-upgrade verification.

| Check | Recovered evidence | Disposition |
| --- | --- | --- |
| Android Flutter | `android-tests-qa-final.log` ends with 138 passed. The earlier `android-qa-verified-tests.log` shows 137. | Passed in the prior run. |
| Desktop Flutter | `windows-qa-verified-tests.log` ends with 35 passed. | Passed in the prior run. |
| Analyzer and build | Android and Windows analyzer logs, launcher build logs, and current debug outputs. | Prior local build completed on each platform. Fresh commands will record exit codes. |
| Desktop native | `windows-native-final.log` contains a failed loopback bind assertion. The report cites a later pass. | Rerun to resolve the apparent conflict. |
| Windows decoder | `windows-decoder-final.log` ends with one passed on generated loopback media. | Passed in the prior run. |
| Android Java, Python, What's New | Counts and outcomes appear in the staged QA report. | Rerun for direct command evidence. |
| Website | `browser.log` reports both themes across five sizes plus the reduced-motion check. Captures and a curated artifact survived. | Browser run recovered. Recheck repository syntax and artifact validation. |
| Android TV wake-lock | `tv-wake-soak.log` reaches 1,207 seconds with the same PID at every sample, awake with stay-on disabled. Midpoint and ending display snapshots show the screen on. `tv-wake-soak-player.log` records wake-lock acquisition and successful Compatibility fallback. | Twenty-minute emulator screen-awake check completed. Continuous playback progress across the full soak needs separate evidence. |
| Prior runtime checks | Device-policy, controlled playback, offline storage and decoder logs, plus mobile, TV and Windows screenshots support the scoped observations in the QA report. | Keep generated-fixture and staged-file results scoped to those flows. |

## Remaining at recovery

- Run fresh automated checks and review the final stabilization diff against the checkpoint. Record phase results here.
- Check which additional local runtime coverage is possible with the existing AVDs and authorized fixtures. Review saved captures for TV focus, source, audio and subtitle controls.
- Physical Philippine-carrier playback, authorized provider-backed end-to-end downloads, real-file-system exhaustion, interruption during a real Wi-Fi-only download, and broader device playback and browsing remain open. Comparative cold/warm performance versus v0.3.2 also remains open.
- Release-only version, exact What's New approval, signing, distribution and publication gates remain outside this local QA session.

Baseline index tree: `e756631193afde9d20db273507d3c64e92ad0998`. Recovered APK SHA-256: FD5A6F3BE2505B46354064A8F7D2AF00096721C1B7044116951A9E9F32C5DE78.


## Native, tooling and website artifact checks — 2026-12-03

- Windows Maven: `mvn -o --batch-mode test` passed 9 tests, zero failures, errors or skips (`resumed/windows-native.log`). The recovered Surefire reports also showed 4 server tests and 5 integration tests passing. The older listener bind failure remains historical evidence.
- Android Java: compiled the current source with Java 21 targeting Java 17, Android API 36 and cached org.json 20250517. Storage budget, startup window, network quality and source provider test programs all passed (four individual `resumed/*Test.log` files).
- Python: 20 tests passed. The separate What's New registration check passed for the existing `0.3.2+24` build. APK toolchain validation passed, and the build APK SHA-256 matched the saved validated copy.
- Website: the recovered curated Pages output passed `tools/check_website.py`, the tracked website JavaScript passed `node --check`, and the staged patch passed `git diff --cached --check`. The prior Chromium run supplies the visual and interaction evidence.

## Flutter analysis and test suites — 2026-12-03

- Root: 138 tests passed. Desktop: 35 tests passed. Both ran with `flutter test --no-pub --reporter expanded`.
- `flutter analyze --no-pub --no-fatal-infos` exited 0 in both packages (153 Android/root and 52 desktop informational diagnostics). There were no errors or warnings.
- Fresh logs: `resumed/android-analysis.log`, `resumed/android-flutter.log`, `resumed/windows-analysis.log`, and `resumed/windows-flutter.log`.

## Runtime rerun began — 2026-12-03

- Windows debug runner rebuilt and the cached native engine passed its handshake. The fresh decoder integration test failed before decoding: the generated fixture reached SEEDING without a bound listener. This matches the preceding session's intermittent native fixture failure. The earlier decoder pass is valid for its run, and the fresh failure keeps this test gate open pending diagnosis.
- Inspected the recovered TV soak ending capture. It shows the generated test pattern at 20:36, corroborating playback at the end of the successful screen-awake run. Recovered audio, subtitle and source picker captures show those dialogs rendered with one audio track, subtitles off and a single generated source. Switching to a different source/audio track or enabling real subtitles still needs a suitable fixture.

## Windows fixture diagnosis — 2026-12-03

- A controlled listener probe using a known Windows UDP exclusion reproduced the exact no-listener state. Libtorrent reported a UDP socket bind permission error even though uTP connections were disabled. The failed decoder run did not capture its selected port, so this reproduces the failure mechanism without identifying that run's exact port. The 20 unforced probe attempts all bound successfully.
- Added a bounded restart to the test-only loopback seeder when there is no bound listener, with three ephemeral bind attempts and a two-second bound per attempt. The native transfer and decoder fixtures share it. Native and decoder reruns are in progress.

## Android TV runtime — 2026-12-03

- Restarted the existing API 36 TV emulator and used its isolated QA user and recovered fixture harness. Restored the authorized generated seed through a loopback TCP relay so the harness could reuse the original endpoint. The harness rejected the native offline channel with `OFFLINE`.
- Reproduced the renderer error and observed runtime fallback to Compatibility with Native Direct and Fast Startup. The retry reached readiness at 5,821 ms and first observed advance at 10,205 ms relative to that attempt. A screenshot shows visible test-pattern frames. Evidence: `resumed/tv-fixture-resumed.log` and `resumed/tv-remote-*.png`.
- Verified D-pad focus moving from the timeline to Back, across to Diagnostics, back to Back, and down to the timeline. Media pause held the picture and timeline at 00:19 across the navigation captures. Media play restored motion and the timeline reached 00:21. This covers the tested player controls on the emulator.

## Windows decoder and website artifact verification — 2026-12-03

- After the fixture change, the Windows native Maven suite passed all 9 tests. The Windows decoder integration passed twice consecutively with separate runner builds. It exercised the real generated media, alternate audio, embedded subtitle selection, seek and playback advancement, verified byte ranges and independent native session shutdown. Evidence: `resumed/windows-native-after-retry.log`, `resumed/windows-decoder-after-retry.log` and `resumed/windows-decoder-repeat.log`.
- The recovered Pages preview contained exactly the workflow's 40 source files and the generated release feed. All 40 copied files matched the current branch byte-for-byte by SHA-256. The prior Chromium results therefore apply to those assets. All three tracked website scripts passed `node --check`. Evidence: `resumed/website-artifact-parity.log` and `resumed/website-javascript-all.log`.

## Android debug build — 2026-12-03

- The pinned Windows launcher rebuilt and validated the shared debug APK. Its SHA-256 exactly matches the recovered validated file. The toolchain and debug APK checks exited 0, and the launcher reported that tracked files were preserved. Evidence: `resumed/android-debug-rebuild.log`, `resumed/android-rebuilt-apk.log` and `resumed/android-rebuilt-apk-sha256.log`.

## Normal Android app smoke — 2026-12-03

- Installed the rebuilt APK into the existing isolated user on each API 36 AVD. Both reached Home with artwork. On TV, D-pad selection opened Search and focused the on-screen keyboard. Downloads was absent from the TV navigation and available on mobile.
- After the mobile app cold launch, Downloads restored the staged completed fixture and the paused synthetic job. With airplane mode enabled and no active default network, the app played the original generated file from Downloads, visibly advancing from 00:02.542 to 00:06.042. Restored the emulator's pre-check connectivity settings. Evidence: `resumed/mobile-normal-downloads.png`, `resumed/mobile-offline-rebuilt-network.log` and `resumed/mobile-offline-rebuilt-{start,progress}.png`.
- A forced-first-bind probe used the excluded UDP port and then the updated Windows fixture retry. It logged the first uTP bind failure and recovered on its second attempt using a different bound port (`resumed/windows-forced-bind-retry.log`).

## Acceptance still open

| Area | Remaining evidence |
| --- | --- |
| Physical mobile and TV | Playback on a physical phone on a Philippine carrier and broader physical-device/remote checks. ADB showed only the two test emulators. |
| Provider-backed Offline Mode | Completion and interruption/retry through the normal provider entry point on Android and Windows using an authorized media mapping. The recovered private fixture exercises native transfer and a separately staged file exercises offline playback. |
| Network and storage | Traffic during a live Wi-Fi-only disconnect and underlying filesystem exhaustion. The existing tests verify that post-disconnect bytes are rejected before writing and that simulated storage limits stop transfers. |
| Broader playback and browsing | Android embedded and external subtitle changes, alternate audio, multiple live source swaps, resume through device restart, dynamic artwork refresh, and broader TV navigation. The recovered TV fixture had one audio track and one source with no subtitles. Windows decoder track changes were verified. |
| Comparative performance and release gates | Matched cold and warm trials against v0.3.2, exact version and What's New approval, signing and distribution verification. Current measurements are from generated fixtures. |

Resume from the stabilization commit on the release worktree. The baseline tree above records what was staged at interruption. Logs and captures from resumed testing live under the local evidence folder's `resumed` subdirectory.

## Final local build and Git checkpoint — 2026-12-03

- The first clean Windows engine build overlapped the TV fixture seed, which held the native DLL open. After stopping that QA helper, a clean engine build passed all 9 native tests, and the packaged engine passed a second standalone handshake. Logs: `resumed/windows-engine-final.log`, `resumed/windows-engine-rebuild-after-fixture-shutdown.log` and `resumed/windows-engine-final-handshake.log`.
- Rebuilt the normal Windows debug runner after the decoder integration so the executable at `desktop/build/windows/x64/runner/Debug/ismegg_desktop.exe` uses the normal app entry point. This last build used default build configuration. The earlier runtime evidence covers the launcher-configured app. Logs: `resumed/windows-normal-debug-build.log` and `resumed/windows-normal-debug-exe-sha256.log`.
- The local QA session finished on `7ce3be2` with the original staged tree `e756631193afde9d20db273507d3c64e92ad0998` intact. Both QA emulators and their private fixture helpers were stopped after verification. This stabilization commit captures the recovered changes and resumed QA results.

## Commit preparation — 2026-12-03

- Rechecked the original index and reviewed the full patch. Updated the roadmap and documented the standalone provider test dependencies. The Android offline regression suite passed 15 tests and the standalone source-provider Java test passed with the documented dependency set.
