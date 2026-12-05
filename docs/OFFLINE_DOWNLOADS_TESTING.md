# Offline downloads acceptance

Android mobile/tablet and Windows only. Android TV / Google TV must not expose download UI or start the worker. Use a controlled, authorized media fixture large enough for a sustained transfer.

## Android lifecycle regression

The v0.4.6 implementation held the queue and local worker in MainActivity; destroying the Activity or removing the task could interrupt downloads. The replacement uses one application-scoped headless Flutter engine, one manifest writer and a dataSync foreground service. The visible UI is a client only. Reopening it attaches to the same runtime. The native torrent session is stopped when the active job ends; the idle worker retains its cleanup fence so a resume cannot race stale cache deletion. Android process termination, force-stop, platform limits and OEM battery policies can still interrupt a transfer.

1. Install a fresh debug build on mobile; use a sufficiently large authorized fixture. Start a download and allow notifications if prompted.
2. Record verified bytes and notification progress. Press Home, use another app for at least 60 seconds, then reopen Downloads. Verify bytes advance.
3. Repeat with screen locked, then swipe the task away from Recents. Verify the notification remains and reopening shows the same job ID and increasing bytes. No duplicate writer or duplicate job.
4. Pause from notification while the app is absent; reopen and resume. Verify previously written bytes are preserved and validated; complete the transfer and play offline.
5. Force-stop via Settings or adb; the service must stop. Reopen, resume the paused job and verify integrity.
6. Test Wi-Fi-only mode, an interrupted connection and a slow verified range. The same range may retry twice; malformed metadata must not retry or write partial data.
7. Check that inactive/failed jobs with known sizes show actual progress, not a full teal track. TV must expose no Downloads entry and have no download service running.
8. Windows: enqueue multiple authorized episodes, minimize, restore, pause/resume and verify local playback. No background worker is added to Windows.

Record build/commit, device, Android version, exact navigation action and bytes before/after. For debugging, capture logcat filtered to IsmeOffline, AndroidRuntime and Flutter; redact credentials, source URLs and media IDs.

CI tests exercise queue integrity, retry boundaries and the view-client contract. They do not establish real-device lifecycle behavior; the above acceptance is required before claiming background downloads work.
