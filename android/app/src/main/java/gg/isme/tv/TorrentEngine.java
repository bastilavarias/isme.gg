package gg.isme.tv;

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
 * Android-only torrent engine. Uses libtorrent's native TCP/uTP/UDP/DHT/swarm
 * transport and stores disposable pieces ONLY in this TV's app-private cache.
 * No remote server mediates or stores the video.
 */
final class TorrentEngine {
    private final File root;
    private final boolean playbackRanking;
    private File activePath;
    private SessionManager session;
    private PieceReadSignal pieceReadSignal;
    // At most one retired native session owns cache files. The next start
    // waits outside the engine lock before checking free disk space.
    private CacheRetirement cleanup;
    private TorrentHandle handle;
    private File movieFile;
    private FileStorage storage;
    private int selectedIndex = -1;
    private int pieceLength;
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
    private MediaCatalog.Source activeHttpSource;
    private List<MediaCatalog.Source> choices = new ArrayList<>();
    // One in-memory candidate snapshot; never persisted to disk.
    private String choiceId = "";
    private String choiceContext = "";
    private MobileQualityPolicy choicePolicy=MobileQualityPolicy.LEGACY, activeQualityPolicy=MobileQualityPolicy.LEGACY, preparedPolicy=MobileQualityPolicy.LEGACY;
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
    private long lastDirectTimeoutAt = -1;
    private static final long BUFFER_URGENCY_LEASE_MS = 6500;
    private StartupPieceWindow startupWindow, startupTail;
    private final PlaybackDemandScheduler playbackDemands = new PlaybackDemandScheduler();
    private final java.util.Map<Integer, Integer> startupDeadlines = new java.util.LinkedHashMap<>();
    private long startupPosition, nextPieceSampleAt, nextPieceProgressAt;
    private int startupStep, pieceRate;
    private boolean pieceProgressUnavailable;
    private long startedAt, resolvedAt = -1, metadataAt = -1, readyAt = -1;
    private long candidateResolvedAt = -1, retirementWaitMs = -1;
    private long usableBytes = -1, totalBytes = -1, inspectedVideoBytes = -1, allocatedVideoBytes = 0;
    private boolean sourceTooLargeForStorage;
    private String failureStage = "", failureType = "";
    private static final String LOW_STORAGE = "Not enough free device storage for playback";
    private static final long STORAGE_CHECK_MS = 1000L;

    private long elapsed() {
        return android.os.SystemClock.elapsedRealtime() - startedAt;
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
        final List<MediaCatalog.Source> rejectedChoices = choices;
        stopLocked();
        choices = rejectedChoices;
        sequence++;
        status = "error";
        error = LOW_STORAGE;
        message = error;
    }
    private final Object lock = new Object();

    TorrentEngine(File privateCache,boolean playbackRanking) {
        this.playbackRanking=playbackRanking;
        root = new File(privateCache, "torrent-pieces");
        // Clear abandoned pieces from a process crash before beginning playback.
        cleanup = CacheRetirement.start(null, root);
    }

    boolean prepareNext(String current,String next,Callable<List<MediaCatalog.Source>> lookup){
        return prepareNext(current,next,MobileQualityPolicy.LEGACY,lookup);
    }
    boolean prepareNext(String current,String next,MobileQualityPolicy policy,Callable<List<MediaCatalog.Source>> lookup){
        synchronized(lock){
            if(!currentId.equals(current)||!"ready".equals(status)||current.equals(next))return false;
            if(nextCandidates!=null&&preparedId.equals(next)&&preparedPolicy==policy&&
                android.os.SystemClock.elapsedRealtime()-preparedAt<PREPARATION_TTL_MS)return true;
            discardPreparationLocked();
            preparedId=next;preparedPolicy=policy;
            preparedAt=android.os.SystemClock.elapsedRealtime();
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
        start(id,name,sourceIndex,directMagnet,episodeKey,fastStart,adaptive,year,null);
    }
    void start(String id, String name, int sourceIndex, String directMagnet, String episodeKey, boolean fastStart, boolean adaptive, String year, MobileQualityPolicy requestedPolicy) {
        start(id,name,sourceIndex,directMagnet,episodeKey,fastStart,adaptive,year,requestedPolicy,"","");
    }
    long start(String id, String name, int sourceIndex, String directMagnet, String episodeKey, boolean fastStart, boolean adaptive, String year, MobileQualityPolicy requestedPolicy,String offlineKey,String offlineIdentity) {
        final long token;
        final MobileQualityPolicy policy;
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
            policy=requestedPolicy!=null?requestedPolicy:id.equals(choiceId)?choicePolicy:MobileQualityPolicy.LEGACY;
            prior = id.equals(choiceId) && policy==choicePolicy && (directMagnet == null || directMagnet.isEmpty())
                ? new ArrayList<>(choiceSnapshot) : new ArrayList<>();
            if (!id.equals(choiceId) || policy!=choicePolicy || (directMagnet != null && !directMagnet.isEmpty())) {
                choiceId = ""; choiceSnapshot.clear();
            }
            // Preserve the policy even when resolution fails before producing a snapshot.
            if(directMagnet==null||directMagnet.isEmpty()){choiceId=id;choicePolicy=policy;}
            if((directMagnet==null||directMagnet.isEmpty())&&nextCandidates!=null&&preparedId.equals(id)&&preparedPolicy==policy&&
                android.os.SystemClock.elapsedRealtime()-preparedAt<PREPARATION_TTL_MS){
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
            lastDirectTimeoutAt = -1;
            startedAt = android.os.SystemClock.elapsedRealtime();
            resolvedAt = metadataAt = readyAt = -1;
            candidateResolvedAt = retirementWaitMs = -1;
            usableBytes = totalBytes = inspectedVideoBytes = -1;
            allocatedVideoBytes = 0; sourceTooLargeForStorage = false;
            failureStage = failureType = "";
            currentId = id;
            activeQualityPolicy=policy;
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
                    if(found.isEmpty())found=MediaCatalog.resolve(imdb,name,policy,playbackRanking);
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
                // A prior decoder may have released its UI while libtorrent
                // still owns gigabytes of disk. Do not race that cleanup.
                final long candidateResolved = elapsed();
                final long retirementStarted = System.nanoTime();
                if (previousCleanup != null && !previousCleanup.awaitClean(25, TimeUnit.SECONDS))
                    throw new IOException("Previous playback cache cleanup failed");
                final long retirementWait = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - retirementStarted);
                synchronized (lock) {
                    if (token != sequence) return;
                    android.util.Log.d("IsmeTorrent", "cache-retirement-ready");
                    candidateResolvedAt = candidateResolved;
                    retirementWaitMs = retirementWait;
                    resolvedAt = elapsed();
                    choices = found;
                    if (directMagnet == null || directMagnet.isEmpty()) {
                        choiceId = id; choicePolicy=policy; choiceSnapshot = new ArrayList<>(found);
                    }
                    imdbId = resolvedImdb;
                    selectedSource = selection;
                    if (chosen.isHttp()) {
                        activeHttpSource = chosen;
                        status = "ready";
                        readyAt = elapsed();
                        message = "Ready to stream over HTTP";
                        return;
                    }
                    activeHttpSource = null;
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
                    session.start();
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
                .put("qualityPolicy",activeQualityPolicy.name().toLowerCase(Locale.ROOT))
                .put("directReadMaxWaitMs", directReadMaxWaitMs)
                .put("lastDirectTimeoutAgeMs", lastDirectTimeoutAt < 0 ? -1 : android.os.SystemClock.elapsedRealtime() - lastDirectTimeoutAt)
                .put("failureStage", failureStage).put("failureType", failureType)
                .put("timing", new JSONObject().put("resolvedMs", resolvedAt)
                    .put("candidateResolvedMs", candidateResolvedAt).put("retirementWaitMs", retirementWaitMs)
                    .put("metadataMs", metadataAt).put("readyMs", readyAt))
                .put("storage", new JSONObject().put("usableBytes", usableBytes)
                    .put("reserveBytes", totalBytes > 0 ? StorageBudget.reserve(totalBytes) : -1)
                    .put("selectedBytes", inspectedVideoBytes)
                    .put("allocatedBytes", allocatedVideoBytes)
                    .put("availableBytes", StorageBudget.available(usableBytes,totalBytes))
                    .put("sourceTooLarge", sourceTooLargeForStorage));
            JSONArray list = new JSONArray();
            for (MediaCatalog.Source source : choices) list.put(source.publicJson());
            data.put("sources", list);
            if (!imdbId.isEmpty()) data.put("imdbId", imdbId);
            if (handle != null && handle.isValid()) {
                try {
                    TorrentStatus st = handle.status();
                    data.put("peers", st.numPeers());
                    data.put("downloadSpeed", st.downloadRate());
                    data.put("progress", Math.round(st.progress() * 100f));
                } catch (Throwable ignored) {}
            }
            if ("ready".equals(status) && activeHttpSource != null) {
                data.put("transport", "http");
                data.put("streamUrl", activeHttpSource.streamUrl);
                data.put("fileName", activeHttpSource.name);
                data.put("bytes", activeHttpSource.bytes > 0 ? activeHttpSource.bytes : JSONObject.NULL);
                JSONObject hdrs = new JSONObject();
                for (java.util.Map.Entry<String, String> entry : activeHttpSource.httpHeaders.entrySet()) {
                    hdrs.put(entry.getKey(), entry.getValue());
                }
                data.put("httpHeaders", hdrs);
                if (!imdbId.isEmpty()) data.put("imdbId", imdbId);
            } else if ("ready".equals(status)) {
                data.put("transport", "torrent");
                data.put("streamUrl", "/stream/video?session=" + sequence);
                data.put("fileName", movieFile.getName());
                data.put("bytes", movieLength);
                if(selectedIndex>=0&&selectedSource>=0&&selectedSource<choices.size())
                    data.put("fileIdentity",choices.get(selectedSource).hash+":"+selectedIndex+":"+movieLength);
                if (!imdbId.isEmpty()) data.put("imdbId", imdbId);
            } else {
                data.put("transport", activeHttpSource != null ? "http" : "torrent");
                data.put("streamUrl", JSONObject.NULL);
            }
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

        File target = new File(activePath, files.filePath(picked)).getCanonicalFile();
        String parent = activePath.getCanonicalPath() + File.separator;
        if (!target.getPath().startsWith(parent)) throw new IOException("Unsafe torrent file path");

        // Metadata polling can lag behind native disk writes. Count only
        // allocated filesystem blocks, never sparse/logical file length.
        allocatedVideoBytes = 0;
        if (target.isFile()) {
            try {
                long blocks = android.system.Os.stat(target.getPath()).st_blocks;
                if (blocks > 0) allocatedVideoBytes = Math.min(longest, Math.multiplyExact(blocks, 512L));
            } catch (Exception ignored) { /* conservative: no allocation credit */ }
        }
        sampleStorage(activePath);
        if (!StorageBudget.fitsRemaining(longest, allocatedVideoBytes, usableBytes, totalBytes)) {
            sourceTooLargeForStorage = StorageBudget.canStart(usableBytes, totalBytes);
            throw new IOException(LOW_STORAGE);
        }

        for (int i = 0; i < files.numFiles(); i++)
            handle.filePriority(i, i == picked ? Priority.DEFAULT : Priority.IGNORE);

        movieFile = target;
        storage = files;
        selectedIndex = picked;
        pieceLength = files.pieceLength();
        fileOffset = files.fileOffset(picked);
        movieLength = files.fileSize(picked);
        android.util.Log.d("IsmeDirect", "piece-aware-config pieceBytes=" + pieceLength + " fileBytes=" + movieLength);
        handle.setSequentialRange(Math.toIntExact(fileOffset / pieceLength));
        if (fastStartup) {
            if (StartupPieceWindow.mayNeedTail(files.fileName(picked)))
                startupTail = StartupPieceWindow.tail(fileOffset, movieLength, pieceLength);
            scheduleStartupLocked(0);
        }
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
            if (startupTail != null) {
                int tailMissing = 0;
                for (long p = startupTail.first; p <= startupTail.last; p++) {
                    int index = (int)p;
                    if (!next.covers(index) && !handle.havePiece(index)) {
                        desired.put(index, Math.max(StartupPieceWindow.TAIL_DEADLINE_MS, step * 2) +
                            (startupTail.last - index) * step);
                        tailMissing++;
                    }
                }
                android.util.Log.d("IsmeDirect", "startup-tail first=" + startupTail.first +
                    " last=" + startupTail.last + " missing=" + tailMissing + " elapsedMs=" + elapsed());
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
            android.util.Log.d("IsmeDirect", "startup-window first=" + next.first +
                " last=" + next.last + " missing=" + desired.size() + " elapsedMs=" + elapsed() +
                " pieceBytes=" + pieceLength + " payloadBps=" + pieceRate + " deadlineStepMs=" + step);
        } catch (RuntimeException | LinkageError failure) {
            finishStartupLocked();
            adaptiveBuffering = false;
            runtimeUrgentUntil = 0;
            clearPriorityWindowLocked();
            android.util.Log.w("IsmeDirect", "priority-window-disabled type=" + failure.getClass().getSimpleName());
        }
    }

    private void finishStartupLocked() {
        if (!fastStartup) return;
        fastStartup = false;
        startupTail = null;
        clearPriorityWindowLocked();
        android.util.Log.d("IsmeDirect", "startup-window-finished elapsedMs=" + elapsed());
    }

    private final PlaybackDemandScheduler.Target playbackTarget = new PlaybackDemandScheduler.Target() {
        public boolean available(int piece) { return handle.havePiece(piece); }
        public void setDeadline(int piece, int milliseconds) { handle.setPieceDeadline(piece, milliseconds); }
        public void resetDeadline(int piece) { handle.resetPieceDeadline(piece); }
    };

    private void samplePieceProfileLocked() {
        long now = android.os.SystemClock.elapsedRealtime();
        if (now < nextPieceSampleAt || handle == null) return;
        nextPieceSampleAt = now + 2000;
        try { pieceRate = Math.max(0, handle.status().downloadPayloadRate()); }
        catch (RuntimeException | LinkageError ignored) { pieceRate = 0; }
    }

    // Native partial blocks are diagnostic only; they never authorize a read.
    // Sample only a blocked piece and never more than once per five seconds.
    private void logPieceProgressLocked(int piece) {
        long now = android.os.SystemClock.elapsedRealtime();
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
            android.util.Log.d("IsmeDirect", "piece-progress piece=" + piece + " pieceBytes=" + pieceLength +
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
                android.util.Log.d("IsmeDirect", "piece-aware-runtime pieceBytes=" + pieceLength +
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
        android.util.Log.w("IsmeDirect", "runtime-demand-disabled type=" + failure.getClass().getSimpleName());
    }

    private void clearPriorityWindowLocked() {
        try {
            if ((startupWindow != null || playbackDemands.hasDeadlines()) && handle != null && handle.isValid()) handle.clearPieceDeadlines();
        } catch (RuntimeException | LinkageError ignored) {
            android.util.Log.w("IsmeDirect", "priority-window-clear-failed");
        }
        startupWindow = null;
        startupDeadlines.clear();
        playbackDemands.clear();
    }

    private void expireBufferUrgencyLocked() {
        if (runtimeUrgentUntil != 0 && android.os.SystemClock.elapsedRealtime() >= runtimeUrgentUntil) {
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
            runtimeUrgentUntil = urgent ? android.os.SystemClock.elapsedRealtime() + BUFFER_URGENCY_LEASE_MS : 0;
            // A healthy player still benefits from a bounded runtime window.
            if (urgent != wasUrgent)
                android.util.Log.d("IsmeDirect", "buffer-urgency=" + urgent);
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
            android.util.Log.d("IsmeDirect", "piece-notifications-enabled");
            return signal;
        } catch (RuntimeException | LinkageError failure) {
            android.util.Log.w("IsmeDirect", "piece-notifications-fallback type=" + failure.getClass().getSimpleName());
            return null;
        }
    }

    long generation() { synchronized (lock) { return sequence; } }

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
            long readStart = android.os.SystemClock.elapsedRealtime();
            long deadline = readStart + 35000;
            long pieceWaitMs = 0, diskIoMs = 0;
            int missingPieces = 0;
            try {
                long seekStart = android.os.SystemClock.elapsedRealtime();
                file.seek(position);
                diskIoMs += android.os.SystemClock.elapsedRealtime() - seekStart;
                while (received < count) {
                    long absolute = offset + position + received;
                    int piece = Math.toIntExact(absolute / pieceSize);
                    int chunk = Math.min(count - received, pieceSize - (int)(absolute % pieceSize));
                    long waitStart = android.os.SystemClock.elapsedRealtime();
                    boolean wasMissing = false;
                    try {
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
                                wasMissing = true;
                            }
                            long remaining = deadline - android.os.SystemClock.elapsedRealtime();
                            if (remaining <= 0) {
                                synchronized (lock) {
                                    if (token != sequence || epoch != directReadEpoch || torrent != handle)
                                        throw new IOException("Playback changed");
                                    lastDirectTimeoutAt = android.os.SystemClock.elapsedRealtime();
                                }
                                throw new IOException("Media data deadline exceeded");
                            }
                            PieceReadSignal.await(signal, piece, observed, remaining);
                        }
                    } finally {
                        pieceWaitMs += android.os.SystemClock.elapsedRealtime() - waitStart;
                        if (wasMissing) missingPieces++;
                    }
                    synchronized (lock) {
                        if (token != sequence || epoch != directReadEpoch || torrent != handle)
                            throw new IOException("Playback changed");
                        long diskStart = android.os.SystemClock.elapsedRealtime();
                        try { file.readFully(data, received, chunk); }
                        finally { diskIoMs += android.os.SystemClock.elapsedRealtime() - diskStart; }
                    }
                    received += chunk;
                }
                nextOffset = position + received;
                return received;
            } finally {
                synchronized (lock) { releaseReadLocked(this, token, epoch, torrent); }
                long totalMs = android.os.SystemClock.elapsedRealtime() - readStart;
                if (totalMs >= 1000) {
                    android.util.Log.d("IsmeDirect", "read-breakdown offset=" + position +
                        " requested=" + count + " received=" + received +
                        " missingPieces=" + missingPieces + " pieceWaitMs=" + pieceWaitMs +
                        " diskIoMs=" + diskIoMs + " totalMs=" + totalMs);
                }
            }
        }

        @Override public void close() throws IOException {
            if (!closed) {
                closed = true;
                file.close();
            }
        }
    }
    /** Called by localhost HTTP handlers; a stale request cannot read the next session. */
    void writeRange(long start, long end, long expectedGeneration, OutputStream output) throws Exception {
        TorrentHandle torrent;
        File file;
        long offset;
        int length;
        long generation;
        synchronized (lock) {
            if (expectedGeneration != sequence || !"ready".equals(status) || handle == null || movieFile == null)
                throw new IOException("Movie not ready");
            torrent = handle; file = movieFile; offset = fileOffset; length = pieceLength;
            generation = sequence;
            if (start < 0 || end < start || end >= movieLength) throw new IOException("Invalid byte range");
            int first = (int) ((offset + start) / length);
            torrent.setSequentialRange(first);
        }
        int initialPiece = (int) ((offset + start) / length);
        waitForPiece(torrent, initialPiece, generation);
        try (RandomAccessFile raf = new RandomAccessFile(file, "r")) {
            raf.seek(start);
            byte[] buffer = new byte[32768];
            long position = start;
            while (position <= end) {
                synchronized (lock) {
                    if (sequence != generation || torrent != handle) throw new IOException("Playback changed");
                }
                int piece = (int) ((offset + position) / length);
                waitForPiece(torrent, piece, generation);
                int remainingInPiece = (int) (length - ((offset + position) % length));
                int n = (int) Math.min(Math.min(remainingInPiece, buffer.length), end - position + 1);
                int received = raf.read(buffer, 0, n);
                if (received < 1) throw new IOException("Torrent data is missing on disk");
                output.write(buffer, 0, received);
                position += received;
            }
            output.flush();
        }
    }

    private void waitForPiece(TorrentHandle torrent, int piece, long generation) throws Exception {
        long deadline = android.os.SystemClock.elapsedRealtime() + 35000;
        while (true) {
            final PieceReadSignal signal;
            final long observed;
            synchronized (lock) {
                if (generation != sequence || torrent != handle || !torrent.isValid())
                    throw new IOException("Playback stopped");
                signal = pieceReadSignal;
                observed = signal == null ? 0 : signal.snapshot(piece);
                if (torrent.havePiece(piece)) return;
            }
            long remaining = deadline - android.os.SystemClock.elapsedRealtime();
            if (remaining <= 0)
                throw new IOException("Media data deadline exceeded");
            PieceReadSignal.await(signal, piece, observed, remaining);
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
            return "video/mp4";
        }
    }

    // Never delete files belonging to an active or incompletely retired session.
    boolean clearIdleCache() {
        synchronized (lock) {
            if (!"idle".equals(status) || session != null || activePath != null) return false;
            if (cleanup != null) {
                if (!cleanup.isDone()) return false;
                try { if (!cleanup.awaitClean(0, TimeUnit.MILLISECONDS)) return false; }
                catch (Exception e) { return false; }
            }
            if (!CacheRetirement.deleteTree(root)) return false;
            choiceId = "";
            choiceSnapshot.clear();
            return !root.exists();
        }
    }

    void stop() { synchronized (lock) { discardPreparationLocked(); stopLocked(); sequence++; } }

    private void stopLocked() {
        activeHttpSource = null;
        fastStartup = false;
        adaptiveBuffering = false;
        runtimeUrgentUntil = 0;
        playbackDemands.clear();
        startupWindow = null;
        startupDeadlines.clear();
        startupPosition = nextPieceSampleAt = nextPieceProgressAt = 0;
        startupStep = pieceRate = 0;
        pieceProgressUnavailable = false;
        startupTail = null;
        lastDirectTimeoutAt = -1;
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

}
