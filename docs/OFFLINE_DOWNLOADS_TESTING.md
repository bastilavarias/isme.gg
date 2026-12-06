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

## Manual download source selection

- Keep Automatic as the default, including bulk queues. The source picker loads the engine's existing candidate list on demand without starting a media transfer. Display the original engine labels, not synthetic quality groups.
- For a single title, open Download source, select a non-first candidate, confirm and verify the selected label in Downloads. Cancel the picker or confirmation and verify no job is added.
- For a batch, choose a source for individual episodes using their source button; unmodified episodes stay Automatic.
- Pause, close and reopen the mobile app, then resume. The selected key and verified file identity must survive. Test provider result reordering with fixtures; an absent selected source must fail rather than silently use a different file.
- Existing v0.4.7 jobs without a saved key retain the verified file identity and must not append mismatched bytes.

## Shared media and external playback

- Android 10+: complete an authorized download and verify the actual file in Movies/isme.gg using Gallery or Files. Do not grant broad photos/videos permissions: app-created MediaStore rows on the primary writable volume do not require them. Partial transfers must not appear. Some galleries omit MKV or unsupported codecs; use Files or an external player.
- Retry a completed v0.4.9 download after updating. Verify that a successful retry removes the private copy only after publication and manifest commit. Confirm export failures display a specific reason on the card and retain the original file. Check a physical device with aliased app storage and a large video whose media scanner metadata is delayed.
- Verify Play offline with a MediaStore content URI, Open with, and deletion from the app. Android 9 keeps private storage and supports Open with without requesting broad storage permission.
- On upgrade, verify an existing completed file migrates without network transfer. Simulate insufficient space or interrupted export: the private verified file remains, and Save to gallery retries. Publication requires temporary space for a second copy; after durable manifest commit the private copy is removed.
- Windows: confirm Downloads/isme.gg contains completed media, Open folder works, deletion removes the app-owned file, and the prior private file is removed only after verified publication. Test unavailable Downloads folder and insufficient storage.
- Verify missing shared files are reported, not streamed again. Shared files can be modified externally; playback checks locator ownership and length rather than rehashing them each time.

CI tests exercise queue integrity, retry boundaries, source selection and the view-client contract. They do not establish real-device lifecycle behavior; the above acceptance is required before claiming background downloads work.
