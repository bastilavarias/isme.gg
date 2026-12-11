package gg.isme.desktop;

import org.json.JSONArray;
import org.json.JSONObject;
import org.libtorrent4j.FileStorage;
import org.libtorrent4j.Priority;
import org.libtorrent4j.SessionManager;
import org.libtorrent4j.Sha1Hash;
import org.libtorrent4j.TorrentHandle;
import org.libtorrent4j.TorrentInfo;
import org.libtorrent4j.TorrentStatus;
import org.libtorrent4j.swig.torrent_flags_t;

import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.Callable;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

/**
 * Desktop port of the Android torrent engine. Uses libtorrent's native TCP/uTP/UDP/DHT/swarm
 * transport and stores disposable pieces ONLY in this process's private cache.
 * No remote server mediates or stores the video.
 */
final class TorrentEngine {
    private final File root;
    private final org.libtorrent4j.SessionParams sessionParams;
    @FunctionalInterface interface SourceLookup { List<MediaCatalog.Source> resolve(String id,String title) throws Exception; }
    private final SourceLookup sourceLookup;
    private File activePath;
    private SessionManager session;
    private PieceReadSignal pieceReadSignal;
    private TorrentHandle handle;
    private File movieFile;
    private FileStorage storage;
    private int selectedIndex = -1;
    private int pieceLength;
    private final Object diskFlushGate = new Object();
    private final java.util.BitSet durablePieces = new java.util.BitSet();
    private long fileOffset;
    private long movieLength;
    private String currentId = "";
    private String title = "";
    private String expectedYear = "";
    private String imdbId = "";
    // Keep request ownership even when storage safety retires the read session.
    private long statusGeneration;
    private String statusId = "";
    private String status = "idle";
    private String message = "";
    private String error = "";
    private int selectedSource = 0;
    private List<MediaCatalog.Source> choices = new ArrayList<>();
    // One in-memory candidate snapshot; never persisted to disk.
    private String choiceId = "";
    private String choiceContext = "";
    private List<MediaCatalog.Source> choiceSnapshot = new ArrayList<>();
    // One disposable candidate-list preparation. It never starts a torrent
    // session or downloads media bytes while the current player is active.
    private FutureTask<List<MediaCatalog.Source>> nextCandidates;
    private String preparedId = "";
    private long preparedAt;
    private static final long PREPARATION_TTL_MS=30*60*1000L;
    private long sequence = 0L;
    private long directReadEpoch, cancelledDirectGeneration = -1;
    private boolean fastStartup, adaptiveBuffering;
    private long runtimeUrgentUntil, directReadMaxWaitMs;
    private static final long BUFFER_URGENCY_LEASE_MS = 6500;
    private StartupPieceWindow startupWindow;
    private final PlaybackDemandScheduler playbackDemands = new PlaybackDemandScheduler();
    private final java.util.Map<Integer, Integer> startupDeadlines = new java.util.LinkedHashMap<>();
    private long startupPosition, nextPieceSampleAt, nextPieceProgressAt;
    private int startupStep, pieceRate;
    private boolean pieceProgressUnavailable;
    private long startedAt, resolvedAt = -1, metadataAt = -1, readyAt = -1;
    private long candidateResolvedAt = -1, retirementWaitMs = -1;
    private long usableBytes = -1, totalBytes = -1, inspectedVideoBytes = -1;
    private String failureStage = "", failureType = "";
    private static final String LOW_STORAGE = "Not enough free device storage for playback";
    private static final long STORAGE_CHECK_MS = 1000L;

    private long elapsed() {
        return DesktopPlatform.elapsedRealtime() - startedAt;
    }

    private void sampleStorage(File location) {
        usableBytes = location.getUsableSpace();
        totalBytes = location.getTotalSpace();
    }

    // Separate from player/status polling: storage safety remains active while
    // the decoder is playing or paused. Never delete files of a live session.
    private void monitorStorage(long token) {
        Thread monitor = new Thread(() -> {
            try {
                while (!Thread.currentThread().isInterrupted()) {
                    synchronized (lock) {
                        if (token != sequence || session == null || activePath == null) return;
                        expireBufferUrgencyLocked();
                        sampleStorage(activePath);
                        if (StorageBudget.shouldStop(usableBytes, totalBytes)) {
                            failStorageLocked();
                            return;
                        }
                        if (fastStartup && startupWindow != null && handle != null && handle.isValid()) {
                            scheduleStartupLocked(startupPosition);
                            if (startupWindow != null && !handle.havePiece(startupWindow.first))
                                logPieceProgressLocked(startupWindow.first);
                        }
                    }
                    Thread.sleep(STORAGE_CHECK_MS);
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
        }, "isme-storage-monitor");
        monitor.setDaemon(true);
        monitor.start();
    }

    private void failStorageLocked() {
        failureStage = status;
        failureType = "StorageBudget";
        stopLocked();
        sequence++;
        status = "error";
        error = LOW_STORAGE;
        message = error;
    }
    private final Object lock = new Object();
    private CacheRetirement cleanup;

    TorrentEngine(File privateCache) { this(privateCache, null); }
    // Package-private injection for isolated integration tests.
    TorrentEngine(File privateCache, org.libtorrent4j.SessionParams params) { this(privateCache, params, MediaCatalog::resolve); }
    TorrentEngine(File privateCache, org.libtorrent4j.SessionParams params, SourceLookup lookup) {
        sessionParams = params;
        sourceLookup = lookup;
        root = new File(privateCache, "torrent-pieces");
        // Clear abandoned pieces from a process crash before beginning playback.
        cleanup = CacheRetirement.start(null, root);
    }

    List<MediaCatalog.Source> lookupOfflineSources(String key,String title) throws Exception {
        return sourceLookup.resolve(key,title);
    }
    boolean prepareNext(String current,String episode,String next,String name){
        return prepareNext(current,episode,next,()->sourceLookup.resolve(next,name));
    }
    boolean prepareNext(String current,String episode,String next,Callable<List<MediaCatalog.Source>> lookup){
        synchronized(lock){
            if(!currentId.equals(current)||!imdbId.equals(episode)||!"ready".equals(status)||episode.equals(next))return false;
            if(nextCandidates!=null&&preparedId.equals(next)&&
                DesktopPlatform.elapsedRealtime()-preparedAt<PREPARATION_TTL_MS)return true;
            discardPreparationLocked();
            preparedId=next;
            preparedAt=DesktopPlatform.elapsedRealtime();
            nextCandidates=new FutureTask<>(lookup);
            Thread worker=new Thread(nextCandidates,"isme-next-preparation");
            worker.setDaemon(true);worker.setPriority(Thread.MIN_PRIORITY);worker.start();
            return true;
        }
    }
    void cancelNext(String current){
        synchronized(lock){if(currentId.equals(current))discardPreparationLocked();}
    }
    private void discardPreparationLocked(){
        if(nextCandidates!=null)nextCandidates.cancel(true);
        nextCandidates=null;preparedId="";preparedAt=0;
    }
    void start(String id, String name, int sourceIndex, String directMagnet, String episodeKey, boolean fastStart, boolean adaptive) {
        start(id,name,sourceIndex,directMagnet,episodeKey,fastStart,adaptive,"");
    }
    void start(String id, String name, int sourceIndex, String directMagnet, String episodeKey, boolean fastStart, boolean adaptive, String year) {
        start(id,name,sourceIndex,directMagnet,episodeKey,fastStart,adaptive,year,"","");
    }
    long start(String id, String name, int sourceIndex, String directMagnet, String episodeKey, boolean fastStart, boolean adaptive, String year,String offlineKey,String offlineIdentity) {
        final long token;
        final String lookupKey = episodeKey.isEmpty() ? id : episodeKey;
        final List<MediaCatalog.Source> prior;
        final FutureTask<List<MediaCatalog.Source>> warmed;
        final CacheRetirement previousCleanup;
        final String context = id + "\n" + episodeKey + "\n" + name + "\n" + MediaFileIdentity.year(year);
        synchronized (lock) {
            if(!context.equals(choiceContext)){
                choiceSnapshot.clear();
                choiceId="";
                choiceContext=context;
            }
            // Reuse the exact candidate snapshot for retries of the same title.
            prior = lookupKey.equals(choiceId) && (directMagnet == null || directMagnet.isEmpty())
                ? new ArrayList<>(choiceSnapshot) : new ArrayList<>();
            if (!lookupKey.equals(choiceId) || (directMagnet != null && !directMagnet.isEmpty())) {
                choiceId = ""; choiceSnapshot.clear();
            }
            if((directMagnet==null||directMagnet.isEmpty())&&nextCandidates!=null&&preparedId.equals(lookupKey)&&
                DesktopPlatform.elapsedRealtime()-preparedAt<PREPARATION_TTL_MS){
                warmed=nextCandidates;
                nextCandidates=null;preparedId="";preparedAt=0;
            }else{discardPreparationLocked();warmed=null;}
            stopLocked();
            token = ++sequence;
            statusGeneration = token;
            statusId = id;
            previousCleanup = cleanup;
            fastStartup = fastStart;
            adaptiveBuffering = adaptive;
            directReadMaxWaitMs = 0;
            startedAt = DesktopPlatform.elapsedRealtime();
            resolvedAt = metadataAt = readyAt = -1;
            candidateResolvedAt = retirementWaitMs = -1;
            usableBytes = totalBytes = inspectedVideoBytes = -1;
            failureStage = failureType = "";
            currentId = id;
            title = name;
            expectedYear=MediaFileIdentity.year(year);
            selectedSource = sourceIndex;
            status = "resolving";
            error = "";
            message = "Finding a compatible torrent source...";
        }
        new Thread(() -> {
            try {
                List<MediaCatalog.Source> found;
                String resolvedImdb = "";
                if (directMagnet != null && !directMagnet.isEmpty()) {
                    java.util.regex.Matcher match = java.util.regex.Pattern
                        .compile("(?i)^magnet:\\?xt=urn:btih:([a-f0-9]{40})(?:&.*)?$")
                        .matcher(directMagnet);
                    if (!match.matches()) throw new IOException("Invalid magnet URI");
                    found = new ArrayList<>();
                    found.add(new MediaCatalog.Source(name, directMagnet, match.group(1),
                        "Unknown", 0, -1, 0));
                } else {
                    String imdb = episodeKey.isEmpty()?(id.startsWith("imdb:") ? id.substring(5) : ""):episodeKey;
                    if (!imdb.matches("tt[0-9]{7,10}(?::[0-9]{1,5}:[0-9]{1,5})?"))
                        throw new IOException("This title has no supported media ID");
                    resolvedImdb = imdb;
                    found=prior;
                    if(found.isEmpty()&&warmed!=null){
                        try{found=warmed.get(12,TimeUnit.SECONDS);}
                        catch(Exception ignored){warmed.cancel(true);}
                    }
                    synchronized(lock){if(token!=sequence)return;}
                    if(found.isEmpty())found=sourceLookup.resolve(imdb,name);
                    if(!imdb.contains(":")){
                        found=MediaCatalog.eligibleMovieSources(found,name,year);
                        if(found.isEmpty())throw new IOException("Movie identity unverified");
                    }
                }
                if (found.isEmpty()) throw new IOException("No matching torrent sources found");
                if(sourceIndex!=0&&offlineKey.isEmpty()&&offlineIdentity.isEmpty())
                    throw new IOException("Playback source selection unavailable");
                int selection = MediaCatalog.offlineSelection(found,sourceIndex,offlineKey,offlineIdentity);
                MediaCatalog.Source chosen = found.get(selection);
                // Retire previous native disk ownership before admitting another file.
                final long candidateResolved = elapsed();
                final long retirementStarted = System.nanoTime();
                if (previousCleanup != null && !previousCleanup.awaitClean(25, TimeUnit.SECONDS))
                    throw new IOException("Previous playback cache cleanup failed");
                final long retirementWait = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - retirementStarted);
                synchronized (lock) {
                    if (token != sequence) return;
                    DesktopPlatform.Log.d("IsmeTorrent", "cache-retirement-ready");
                    candidateResolvedAt = candidateResolved;
                    retirementWaitMs = retirementWait;
                    resolvedAt = elapsed();
                    choices = found;
                    if (directMagnet == null || directMagnet.isEmpty()) {
                        choiceId = lookupKey; choiceSnapshot = new ArrayList<>(found);
                    }
                    imdbId = resolvedImdb;
                    selectedSource = selection;
                    status = "loading";
                    message = "Connecting to torrent peers...";
                    activePath = new File(root, "session-" + token);
                    if (!activePath.exists() && !activePath.mkdirs()) throw new IOException("Could not create private cache");
                    sampleStorage(activePath);
                    if (!StorageBudget.canStart(usableBytes, totalBytes)) {
                        failStorageLocked();
                        return;
                    }
                    session = new SessionManager(false);
                    if (sessionParams == null) session.start(); else session.start(sessionParams);
                    pieceReadSignal = attachPieceNotifications(session);
                    session.download(chosen.magnet, activePath, new torrent_flags_t());
                    monitorStorage(token);
                }
            } catch (Throwable failure) {
                synchronized (lock) {
                    if (token == sequence) {
                        failureStage = status;
                        failureType = failure.getClass().getSimpleName();
                        status = "error";
                        error = failure.getMessage() == null ? failure.getClass().getSimpleName() : failure.getMessage();
                        message = error;
                    }
                }
            }
        }, "isme-torrent-start").start();
        return token;
    }

    JSONObject state() throws Exception {
        synchronized (lock) {
            if ("loading".equals(status) && session != null && !choices.isEmpty()) {
                MediaCatalog.Source source = choices.get(selectedSource);
                handle = session.find(Sha1Hash.parseHex(source.hash));
                if (handle != null && handle.isValid()) {
                    TorrentInfo ti = handle.torrentFile();
                    if (ti != null && ti.isValid()) {
                        metadataAt = elapsed();
                        try { prepareVideo(ti); }
                        catch (Exception e) {
                            if (LOW_STORAGE.equals(e.getMessage())) failStorageLocked();
                            else { failureStage = "metadata-validation"; failureType = e.getClass().getSimpleName(); status = "error"; error = e.getMessage() == null ? "Media validation failed" : e.getMessage(); message = error; }
                        }
                    }
                }
            }
            if ("buffering".equals(status) && handle != null && movieFile != null) {
                int first = (int)(fileOffset / pieceLength);
                if (handle.isValid() && handle.havePiece(first) && movieFile.isFile()) {
                    status = "ready";
                    readyAt = elapsed();
                    message = "Ready to stream from peers";
                }
            }
            JSONObject data = new JSONObject().put("id", "error".equals(status) ? statusId : currentId)
                .put("generation", "error".equals(status) ? statusGeneration : sequence).put("title", title)
                .put("status", status).put("message", message)
                .put("selectedSource", selectedSource)
                .put("directReadMaxWaitMs", directReadMaxWaitMs)
                .put("failureStage", failureStage).put("failureType", failureType)
                .put("timing", new JSONObject().put("resolvedMs", resolvedAt)
                    .put("candidateResolvedMs", candidateResolvedAt).put("retirementWaitMs", retirementWaitMs)
                    .put("metadataMs", metadataAt).put("readyMs", readyAt))
                .put("storage", new JSONObject().put("usableBytes", usableBytes)
                    .put("reserveBytes", totalBytes > 0 ? StorageBudget.reserve(totalBytes) : -1)
                    .put("selectedBytes", inspectedVideoBytes)
                    .put("availableBytes", StorageBudget.available(usableBytes,totalBytes)));
            JSONArray list = new JSONArray();
            for (MediaCatalog.Source source : choices) list.put(source.publicJson());
            data.put("sources", list);
            if (!imdbId.isEmpty()) data.put("imdbId", imdbId);
            data.put("preparedEpisode", preparedId);
            data.put("preparationReady", nextCandidates != null && nextCandidates.isDone() && !nextCandidates.isCancelled());
            if (handle != null && handle.isValid()) {
                try {
                    TorrentStatus st = handle.status();
                    data.put("peers", st.numPeers());
                    data.put("downloadSpeed", st.downloadRate());
                    data.put("progress", Math.round(st.progress() * 100f));
                } catch (Throwable ignored) {}
            }
            if ("ready".equals(status)) {
                data.put("streamUrl", "/stream/video?session=" + sequence);
                data.put("fileName", movieFile.getName());
                data.put("bytes", movieLength);
                if(selectedIndex>=0&&selectedSource>=0&&selectedSource<choices.size())
                    data.put("fileIdentity",choices.get(selectedSource).hash+":"+selectedIndex+":"+movieLength);
                if (!imdbId.isEmpty()) data.put("imdbId", imdbId);
            } else data.put("streamUrl", JSONObject.NULL);
            if (!error.isEmpty()) data.put("error", error);
            return data;
        }
    }

    private void prepareVideo(TorrentInfo ti) throws Exception {
        FileStorage files = ti.files();
        if (files == null || files.numFiles() == 0) return;
        long longest = 0L;
        int picked = -1;
        int playable=0;
        boolean episodic=imdbId.contains(":");
        int exactIndex=choices.get(selectedSource).fileIndex;
        if(exactIndex>=files.numFiles()){
            if(episodic)throw new IOException("Episode file index unavailable");
            throw new MediaFileIdentity.CandidateIdentityFailure("Movie file index unavailable");
        }
        for (int i = 0; i < files.numFiles(); i++) {
            String filename = files.fileName(i).toLowerCase(Locale.ROOT);
            if (!filename.matches(".*\\.(mp4|m4v|webm|mkv|mov)$")) continue;
            playable++;
            if(exactIndex>=0&&i!=exactIndex)continue;
            if (files.fileSize(i) > longest) {
                longest = files.fileSize(i);
                picked = i;
            }
        }
        if(exactIndex<0&&playable!=1){
            if(episodic)throw new IOException("Episode file could not be identified unambiguously");
            throw new MediaFileIdentity.CandidateIdentityFailure("Movie file could not be identified unambiguously");
        }
        if (picked < 0) throw new IOException("No playable video file found");
        if (episodic && MediaFileIdentity.conflictingEpisode(files.fileName(picked), imdbId))
            throw new IOException("Episode identity mismatch");
        if(!episodic&&!imdbId.isEmpty()&&(MediaFileIdentity.conflictingYear(files.fileName(picked),title,expectedYear)||
            MediaFileIdentity.conflictingYear(choices.get(selectedSource).name,title,expectedYear)))
            throw new MediaFileIdentity.CandidateIdentityFailure("Movie release year mismatch");
        if(!episodic&&!imdbId.isEmpty()&&
                !MediaFileIdentity.movieEvidence(files.fileName(picked),title,expectedYear))
            throw new MediaFileIdentity.CandidateIdentityFailure("Movie file identity unverified");
        inspectedVideoBytes = longest;
        if (longest > MediaCatalog.MAX_BYTES || longest <= 0)
            throw new IOException("Video exceeds 7 GiB device cache limit");

        sampleStorage(activePath);
        if (!StorageBudget.fits(longest, usableBytes, totalBytes))
            throw new IOException(LOW_STORAGE);

        for (int i = 0; i < files.numFiles(); i++)
            handle.filePriority(i, i == picked ? Priority.DEFAULT : Priority.IGNORE);

        File target = new File(activePath, files.filePath(picked)).getCanonicalFile();
        String parent = activePath.getCanonicalPath() + File.separator;
        if (!target.getPath().startsWith(parent)) throw new IOException("Unsafe torrent file path");

        movieFile = target;
        storage = files;
        selectedIndex = picked;
        pieceLength = files.pieceLength();
        fileOffset = files.fileOffset(picked);
        movieLength = files.fileSize(picked);
        DesktopPlatform.Log.d("IsmeDirect", "piece-aware-config pieceBytes=" + pieceLength + " fileBytes=" + movieLength);
        handle.setSequentialRange(Math.toIntExact(fileOffset / pieceLength));
        if (fastStartup) scheduleStartupLocked(0);
        status = "buffering";
        message = "Waiting for verified initial data";
    }

    /** Keep the existing readiness gate. Deadline hints are best effort and
     * never permit unverified reads or delay handing the file to Media3. */
    private void scheduleStartupLocked(long position) {
        expireBufferUrgencyLocked();
        if (fastStartup && elapsed() >= 110000) finishStartupLocked();
        if (!fastStartup || handle == null || !handle.isValid()) return;
        try {
            startupPosition = position;
            samplePieceProfileLocked();
            long bytes = PlaybackDemandScheduler.startupBytes(pieceLength, pieceRate);
            int step = PlaybackDemandScheduler.deadlineStep(pieceLength, pieceRate);
            // Align the target to the first requested piece, not the tiny decoder
            // read offset. This keeps the same plan for reads within a piece.
            long absolute = Math.addExact(fileOffset, position);
            long aligned = Math.max(0L, absolute - absolute % pieceLength - fileOffset);
            StartupPieceWindow next = StartupPieceWindow.at(fileOffset, movieLength, pieceLength, aligned, bytes);
            if (startupWindow != null && startupWindow.first == next.first &&
                    startupWindow.last == next.last && startupStep == step) return;
            startupWindow = next;
            startupStep = step;
            java.util.Map<Integer, Integer> desired = new java.util.LinkedHashMap<>();
            for (long p = next.first; p <= next.last; p++) {
                int index = (int)p;
                if (!handle.havePiece(index)) desired.put(index, (index - next.first) * step);
            }
            // Keep unchanged deadlines and partial work; only remove obsolete hints.
            for (int index : startupDeadlines.keySet())
                if (!desired.containsKey(index)) handle.resetPieceDeadline(index);
            for (java.util.Map.Entry<Integer, Integer> entry : desired.entrySet()) {
                Integer previous = startupDeadlines.get(entry.getKey());
                if (previous == null || !previous.equals(entry.getValue()))
                    handle.setPieceDeadline(entry.getKey(), entry.getValue());
            }
            startupDeadlines.clear();
            startupDeadlines.putAll(desired);
            DesktopPlatform.Log.d("IsmeDirect", "startup-window first=" + next.first +
                " last=" + next.last + " missing=" + desired.size() + " elapsedMs=" + elapsed() +
                " pieceBytes=" + pieceLength + " payloadBps=" + pieceRate + " deadlineStepMs=" + step);
        } catch (RuntimeException | LinkageError failure) {
            finishStartupLocked();
            adaptiveBuffering = false;
            runtimeUrgentUntil = 0;
            clearPriorityWindowLocked();
            DesktopPlatform.Log.w("IsmeDirect", "priority-window-disabled type=" + failure.getClass().getSimpleName());
        }
    }

    private void finishStartupLocked() {
        if (!fastStartup) return;
        fastStartup = false;
        clearPriorityWindowLocked();
        DesktopPlatform.Log.d("IsmeDirect", "startup-window-finished elapsedMs=" + elapsed());
    }

    private final PlaybackDemandScheduler.Target playbackTarget = new PlaybackDemandScheduler.Target() {
        public boolean available(int piece) { return handle.havePiece(piece); }
        public void setDeadline(int piece, int milliseconds) { handle.setPieceDeadline(piece, milliseconds); }
        public void resetDeadline(int piece) { handle.resetPieceDeadline(piece); }
    };

    private void samplePieceProfileLocked() {
        long now = DesktopPlatform.elapsedRealtime();
        if (now < nextPieceSampleAt || handle == null) return;
        nextPieceSampleAt = now + 2000;
        try { pieceRate = Math.max(0, handle.status().downloadPayloadRate()); }
        catch (RuntimeException | LinkageError ignored) { pieceRate = 0; }
    }

    // Native partial blocks are diagnostic only; they never authorize a read.
    // Sample only a blocked piece and never more than once per five seconds.
    private void logPieceProgressLocked(int piece) {
        long now = DesktopPlatform.elapsedRealtime();
        if (now < nextPieceProgressAt || pieceProgressUnavailable || handle == null) return;
        nextPieceProgressAt = now + 5000;
        try {
            int finished = 0, blocks = -1, requested = 0;
            for (org.libtorrent4j.PartialPieceInfo info : handle.getDownloadQueue()) {
                if (info.pieceIndex() == piece) {
                    finished = info.finished();
                    blocks = info.blocksInPiece();
                    requested = info.requested();
                    break;
                }
            }
            DesktopPlatform.Log.d("IsmeDirect", "piece-progress piece=" + piece + " pieceBytes=" + pieceLength +
                " finishedBlocks=" + finished + " blocks=" + blocks + " requestedBlocks=" + requested +
                " payloadBps=" + pieceRate + " elapsedMs=" + elapsed());
        } catch (RuntimeException | LinkageError ignored) { pieceProgressUnavailable = true; }
    }

    private void scheduleReadLocked(Object reader, long position) {
        if (fastStartup) scheduleStartupLocked(position);
        if (fastStartup || !adaptiveBuffering || handle == null || !handle.isValid()) return;
        try {
            expireBufferUrgencyLocked();
            samplePieceProfileLocked();
            boolean urgent = runtimeUrgentUntil != 0;
            if (playbackDemands.configure(pieceLength, pieceRate, urgent))
                DesktopPlatform.Log.d("IsmeDirect", "piece-aware-runtime pieceBytes=" + pieceLength +
                    " payloadBps=" + pieceRate + " aheadTargetBytes=" +
                    PlaybackDemandScheduler.runtimeBytes(pieceLength, pieceRate, urgent) +
                    " deadlineStepMs=" + PlaybackDemandScheduler.deadlineStep(pieceLength, pieceRate) +
                    " urgent=" + urgent);
            playbackDemands.request(reader, fileOffset, movieLength, pieceLength, position, playbackTarget);
        } catch (RuntimeException | LinkageError failure) {
            disablePlaybackDemandsLocked(failure);
        }
    }

    private void releaseReadLocked(Object reader, long token, long epoch, TorrentHandle torrent) {
        if (token != sequence || epoch != directReadEpoch || torrent != handle || !adaptiveBuffering) return;
        try {
            playbackDemands.release(reader, fileOffset, movieLength, pieceLength, playbackTarget);
        } catch (RuntimeException | LinkageError failure) {
            disablePlaybackDemandsLocked(failure);
        }
    }

    private void disablePlaybackDemandsLocked(Throwable failure) {
        // Keep the existing verified sequential path when native hints fail.
        adaptiveBuffering = false;
        runtimeUrgentUntil = 0;
        try { if (handle != null && handle.isValid()) handle.clearPieceDeadlines(); }
        catch (RuntimeException | LinkageError ignored) { }
        playbackDemands.clear();
        DesktopPlatform.Log.w("IsmeDirect", "runtime-demand-disabled type=" + failure.getClass().getSimpleName());
    }

    private void clearPriorityWindowLocked() {
        try {
            if ((startupWindow != null || playbackDemands.hasDeadlines()) && handle != null && handle.isValid()) handle.clearPieceDeadlines();
        } catch (RuntimeException | LinkageError ignored) {
            DesktopPlatform.Log.w("IsmeDirect", "priority-window-clear-failed");
        }
        startupWindow = null;
        startupDeadlines.clear();
        playbackDemands.clear();
    }

    private void expireBufferUrgencyLocked() {
        if (runtimeUrgentUntil != 0 && DesktopPlatform.elapsedRealtime() >= runtimeUrgentUntil) {
            runtimeUrgentUntil = 0;
            // Runtime deadlines follow reader demand, not the urgency lease.
        }
    }

    void updateDirectBuffer(long expectedGeneration, boolean urgent) {
        synchronized (lock) {
            if (expectedGeneration != sequence || !adaptiveBuffering || !"ready".equals(status)
                    || expectedGeneration == cancelledDirectGeneration) return;
            expireBufferUrgencyLocked();
            boolean wasUrgent = runtimeUrgentUntil != 0;
            runtimeUrgentUntil = urgent ? DesktopPlatform.elapsedRealtime() + BUFFER_URGENCY_LEASE_MS : 0;
            // A healthy player still benefits from a bounded runtime window.
            if (urgent != wasUrgent)
                DesktopPlatform.Log.d("IsmeDirect", "buffer-urgency=" + urgent);
        }
    }

    void finishDirectStartup(long expectedGeneration) {
        synchronized (lock) {
            if (expectedGeneration == sequence) finishStartupLocked();
        }
    }

    private static PieceReadSignal attachPieceNotifications(SessionManager owner) {
        final PieceReadSignal signal = new PieceReadSignal();
        try {
            owner.addListener(new org.libtorrent4j.AlertListener() {
                @Override public int[] types() {
                    return new int[] {org.libtorrent4j.alerts.AlertType.PIECE_FINISHED.swig()};
                }
                @Override public void alert(org.libtorrent4j.alerts.Alert<?> alert) {
                    if (alert instanceof org.libtorrent4j.alerts.PieceFinishedAlert)
                        signal.pieceFinished(((org.libtorrent4j.alerts.PieceFinishedAlert) alert).pieceIndex());
                }
            });
            DesktopPlatform.Log.d("IsmeDirect", "piece-notifications-enabled");
            return signal;
        } catch (RuntimeException | LinkageError failure) {
            DesktopPlatform.Log.w("IsmeDirect", "piece-notifications-fallback type=" + failure.getClass().getSimpleName());
            return null;
        }
    }

    long generation() { synchronized (lock) { return sequence; } }

    /**
     * havePiece confirms a verified piece, but does not guarantee visibility
     * through an independent RandomAccessFile while native writes are pending.
     * Establish a native disk-cache flush barrier before serving new pieces.
     * The barrier is shared by readers and batched over already verified pieces.
     */
    private void ensureDiskVisible(TorrentHandle torrent, int piece, long token,
            long epoch, long deadline) throws Exception {
        synchronized (diskFlushGate) {
            final SessionManager owner;
            final java.util.BitSet snapshot = new java.util.BitSet();
            final java.util.concurrent.CountDownLatch flushed = new java.util.concurrent.CountDownLatch(1);
            final org.libtorrent4j.AlertListener listener;
            synchronized (lock) {
                if (token != sequence || epoch != directReadEpoch || torrent != handle || !torrent.isValid())
                    throw new IOException("Playback changed");
                if (!torrent.havePiece(piece)) {
                    durablePieces.clear(piece);
                    throw new IOException("Verified piece no longer available");
                }
                if (durablePieces.get(piece)) return;
                owner = session;
                if (owner == null) throw new IOException("Playback changed");
                TorrentInfo info = torrent.torrentFile();
                int end = Math.min(info.numPieces(), piece + 64);
                for (int p = piece; p < end; p++) {
                    if (torrent.havePiece(p)) snapshot.set(p);
                }
                final Sha1Hash hash = torrent.infoHash();
                listener = new org.libtorrent4j.AlertListener() {
                    @Override public int[] types() {
                        return new int[] {org.libtorrent4j.alerts.AlertType.CACHE_FLUSHED.swig()};
                    }
                    @Override public void alert(org.libtorrent4j.alerts.Alert<?> alert) {
                        if (alert instanceof org.libtorrent4j.alerts.CacheFlushedAlert event &&
                            hash.equals(event.handle().infoHash())) flushed.countDown();
                    }
                };
                owner.addListener(listener);
                try { torrent.flushCache(); }
                catch (Throwable failure) { owner.removeListener(listener); throw failure; }
            }
            try {
                while (!flushed.await(125, TimeUnit.MILLISECONDS)) {
                    synchronized (lock) {
                        if (token != sequence || epoch != directReadEpoch || torrent != handle)
                            throw new IOException("Playback changed");
                    }
                    if (DesktopPlatform.elapsedRealtime() >= deadline)
                        throw new IOException("Verified media disk flush timed out");
                }
                synchronized (lock) {
                    if (token != sequence || epoch != directReadEpoch || torrent != handle)
                        throw new IOException("Playback changed");
                    durablePieces.or(snapshot);
                }
            } finally { owner.removeListener(listener); }
        }
    }

    /** A seekable, read-only view of one selected file in one generation.
     * No socket, no unverified reads, no exposure of the cache path.
     */
    DirectReader openDirectReader(long expectedGeneration) throws IOException {
        synchronized (lock) {
            if (expectedGeneration != sequence || expectedGeneration == cancelledDirectGeneration ||
                    !"ready".equals(status) || handle == null || movieFile == null || pieceLength <= 0)
                throw new IOException("Movie not ready");
            return new DirectReader(handle, new RandomAccessFile(movieFile, "r"),
                fileOffset, pieceLength, movieLength, expectedGeneration, directReadEpoch);
        }
    }

    void cancelDirectReaders(long expectedGeneration) {
        synchronized (lock) {
            if (expectedGeneration == sequence) {
                finishStartupLocked();
                runtimeUrgentUntil = 0;
                clearPriorityWindowLocked();
                directReadEpoch++;
                cancelledDirectGeneration = expectedGeneration;
                if (pieceReadSignal != null) pieceReadSignal.wakeAll();
            }
        }
    }

    final class DirectReader implements java.io.Closeable {
        private final TorrentHandle torrent;
        private final RandomAccessFile file;
        private final long offset, size, token, epoch;
        private final int pieceSize;
        private long nextOffset = -1;
        private boolean closed;

        DirectReader(TorrentHandle torrent, RandomAccessFile file, long offset,
                int pieceSize, long size, long token, long epoch) {
            this.torrent = torrent;
            this.file = file;
            this.offset = offset;
            this.pieceSize = pieceSize;
            this.size = size;
            this.token = token;
            this.epoch = epoch;
        }

        long size() { return size; }

        void recordWait(long waitMs) {
            synchronized (lock) {
                if (adaptiveBuffering && token == sequence && epoch == directReadEpoch && torrent == handle)
                    directReadMaxWaitMs = Math.max(directReadMaxWaitMs, waitMs);
            }
        }

        // Android delivers callbacks serially per descriptor. Fill the entire
        // requested range (except EOF); a short FUSE read can be zero-padded.
        int read(long position, int requested, byte[] data) throws Exception {
            if (closed || position < 0 || requested < 0 || requested > data.length)
                throw new IOException("Invalid direct read");
            synchronized (lock) {
                if (token != sequence || epoch != directReadEpoch || torrent != handle || !torrent.isValid())
                    throw new IOException("Playback changed");
                if (position >= size || requested == 0) return 0;
                if (position != nextOffset)
                    torrent.setSequentialRange(Math.toIntExact((offset + position) / pieceSize));
                if (fastStartup) scheduleStartupLocked(position);
            }
            int count = (int)Math.min((long)requested, size - position);
            int received = 0;
            long deadline = DesktopPlatform.elapsedRealtime() + 35000;
            try {
                file.seek(position);
                while (received < count) {
                    long absolute = offset + position + received;
                    int piece = Math.toIntExact(absolute / pieceSize);
                    int chunk = Math.min(count - received, pieceSize - (int)(absolute % pieceSize));
                    while (true) {
                        final PieceReadSignal signal;
                        final long observed;
                        synchronized (lock) {
                            if (token != sequence || epoch != directReadEpoch || torrent != handle || !torrent.isValid())
                                throw new IOException("Playback changed");
                            scheduleReadLocked(this, position + received);
                            signal = pieceReadSignal;
                            observed = signal == null ? 0 : signal.snapshot(piece);
                            if (torrent.havePiece(piece)) break;
                            logPieceProgressLocked(piece);
                            durablePieces.clear(piece);
                        }
                        long remaining = deadline - DesktopPlatform.elapsedRealtime();
                        if (remaining <= 0)
                            throw new IOException("Media data deadline exceeded");
                        PieceReadSignal.await(signal, piece, observed, remaining);
                    }
                    ensureDiskVisible(torrent, piece, token, epoch, deadline);
                    synchronized (lock) {
                        if (token != sequence || epoch != directReadEpoch || torrent != handle || !torrent.havePiece(piece))
                            throw new IOException("Playback changed or piece lost");
                        file.readFully(data, received, chunk);
                    }
                    received += chunk;
                }
                nextOffset = position + received;
                return received;
            } finally {
                synchronized (lock) { releaseReadLocked(this, token, epoch, torrent); }
            }
        }

        @Override public void close() throws IOException {
            if (!closed) {
                closed = true;
                file.close();
            }
        }
    }
    /** Use the same verified-piece reader for decoder HTTP seeks and sequential reads. */
    void writeRange(long start, long end, long expectedGeneration, OutputStream output) throws Exception {
        try (DirectReader reader = openDirectReader(expectedGeneration)) {
            if (start < 0 || end < start || end >= reader.size()) throw new IOException("Invalid byte range");
            byte[] buffer = new byte[32768];
            long position = start;
            while (position <= end) {
                updateDirectBuffer(expectedGeneration, true);
                int requested = (int)Math.min(buffer.length, end - position + 1);
                long started = DesktopPlatform.elapsedRealtime();
                int count = reader.read(position, requested, buffer);
                reader.recordWait(DesktopPlatform.elapsedRealtime() - started);
                if (count != requested) throw new IOException("Incomplete verified range");
                output.write(buffer, 0, count);
                position += count;
            }
            output.flush();
        }
    }

    String currentImdbId() { synchronized (lock) { return imdbId; } }
    String currentFileName() { synchronized (lock) { return movieFile == null ? "" : movieFile.getName(); } }
    long movieSize() { synchronized (lock) { return movieLength; } }
    String mimeType() {
        synchronized (lock) {
            String filename = movieFile == null ? "" : movieFile.getName().toLowerCase(Locale.ROOT);
            if (filename.endsWith(".webm")) return "video/webm";
            if (filename.endsWith(".mkv")) return "video/x-matroska";
            if (filename.endsWith(".mov")) return "video/quicktime";
            return "video/mp4";
        }
    }

    void stop() { synchronized (lock) { discardPreparationLocked(); stopLocked(); sequence++; } }

    private void stopLocked() {
        fastStartup = false;
        adaptiveBuffering = false;
        runtimeUrgentUntil = 0;
        playbackDemands.clear();
        startupWindow = null;
        startupDeadlines.clear();
        startupPosition = nextPieceSampleAt = nextPieceProgressAt = 0;
        startupStep = pieceRate = 0;
        pieceProgressUnavailable = false;
        durablePieces.clear();
        if (pieceReadSignal != null) pieceReadSignal.wakeAll();
        pieceReadSignal = null;
        SessionManager previous = session;
        File oldPath = activePath;
        activePath = null;
        session = null; handle = null; movieFile = null; storage = null;
        pieceLength = 0; selectedIndex = -1; movieLength = 0; fileOffset = 0;
        choices = new ArrayList<>(); status = "idle"; currentId = ""; title = "";
        message = "Choose a title to begin"; error = ""; imdbId = "";
        // Stop and delete asynchronously, outside the UI/main thread.
        if (previous != null || oldPath != null)
            cleanup = CacheRetirement.start(previous == null ? null : previous::stop, oldPath);
    }

    void awaitCleanup() {
        final CacheRetirement retired;
        synchronized (lock) { retired = cleanup; }
        if (retired == null) return;
        try {
            if (!retired.awaitClean(8, TimeUnit.SECONDS))
                DesktopPlatform.Log.w("IsmeTorrent", "Cache retirement incomplete");
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
        } catch (Exception failure) {
            DesktopPlatform.Log.w("IsmeTorrent", "Cache retirement wait failed: " + failure.getClass().getSimpleName());
        }
    }
}
