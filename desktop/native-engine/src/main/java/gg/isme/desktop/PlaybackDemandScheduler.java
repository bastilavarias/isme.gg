package gg.isme.desktop;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Runtime-only demand window. Called under TorrentEngine's session lock.
 * All active readers retain their blocking piece; only the latest reader
 * gets speculative forward deadlines. Normal sequential downloading remains
 * enabled. No reads are authorized by this class.
 */
final class PlaybackDemandScheduler {
    private static final long AHEAD_BYTES = 4L * 1024 * 1024;
    private static final int MAX_WINDOW_PIECES = 8;
    private static final int STEP_MS = 250;
    private final Map<Object, Integer> blocking = new LinkedHashMap<>();
    private final Map<Integer, Integer> applied = new LinkedHashMap<>();
    private int focused = -1;
    private long aheadBytes = AHEAD_BYTES;
    private int stepMs = STEP_MS;
    private boolean profileChanged;

    // Quantized tiers avoid reissuing deadlines with every speed sample.
    // Slow large-piece swarms keep the urgent request ahead of speculation.
    static long startupBytes(int pieceSize, int bytesPerSecond) {
        if (pieceSize < 4L * 1024 * 1024) return 2L * 1024 * 1024;
        return bytesPerSecond >= pieceSize / 4L
            ? Math.min(32L * 1024 * 1024, 2L * pieceSize)
            : 2L * 1024 * 1024;
    }

    static long runtimeBytes(int pieceSize, int bytesPerSecond, boolean urgent) {
        if (bytesPerSecond <= 0) return AHEAD_BYTES;
        if (pieceSize >= 4L * 1024 * 1024 && bytesPerSecond < pieceSize / 4L)
            return AHEAD_BYTES;
        long target = (long)bytesPerSecond * (urgent ? 2 : 4);
        return target >= 32L * 1024 * 1024 ? 32L * 1024 * 1024
            : target >= 16L * 1024 * 1024 ? 16L * 1024 * 1024
            : target >= 8L * 1024 * 1024 ? 8L * 1024 * 1024 : AHEAD_BYTES;
    }

    static int deadlineStep(int pieceSize, int bytesPerSecond) {
        if (pieceSize < 4L * 1024 * 1024) return STEP_MS;
        if (bytesPerSecond <= 0 || bytesPerSecond < pieceSize / 4L) return 4000;
        return bytesPerSecond < pieceSize ? 2000 : 500;
    }

    boolean configure(int pieceSize, int bytesPerSecond, boolean urgent) {
        long nextAhead = runtimeBytes(pieceSize, bytesPerSecond, urgent);
        int nextStep = deadlineStep(pieceSize, bytesPerSecond);
        if (nextAhead != aheadBytes || nextStep != stepMs) {
            aheadBytes = nextAhead;
            stepMs = nextStep;
            profileChanged = true;
            return true;
        }
        return false;
    }

    interface Target {
        boolean available(int piece);
        void setDeadline(int piece, int milliseconds);
        void resetDeadline(int piece);
    }

    void request(Object reader, long fileOffset, long fileSize, int pieceSize,
                 long position, Target target) {
        if (fileOffset < 0 || fileSize <= 0 || pieceSize <= 0 ||
                position < 0 || position >= fileSize)
            throw new IllegalArgumentException("Invalid playback demand");
        int piece = Math.toIntExact(Math.addExact(fileOffset, position) / pieceSize);
        Integer previous = blocking.get(reader);
        // Keep the most recent distinct demand at the end of the map.
        // Repeated polls and small reads inside the same piece do no JNI work.
        if (previous != null && previous == piece) {
            if (profileChanged) reconcile(fileOffset, fileSize, pieceSize, target);
            return;
        }
        blocking.remove(reader);
        blocking.put(reader, piece);
        if (previous == null && focused == piece && !profileChanged) return;
        focused = piece;
        reconcile(fileOffset, fileSize, pieceSize, target);
    }

    void release(Object reader, long fileOffset, long fileSize, int pieceSize, Target target) {
        Integer released = blocking.remove(reader);
        if (released == null || blocking.containsValue(released)) return;
        if (released == focused) {
            if (blocking.isEmpty()) return; // Retain the bounded forward window.
            for (int piece : blocking.values()) focused = piece;
        }
        reconcile(fileOffset, fileSize, pieceSize, target);
    }

    private void reconcile(long fileOffset, long fileSize, int pieceSize, Target target) {
        profileChanged = false;
        Map<Integer, Integer> desired = new LinkedHashMap<>();
        for (int piece : blocking.values()) desired.put(piece, 0);
        if (focused >= 0) {
            long lastFilePiece = Math.addExact(fileOffset, fileSize - 1) / pieceSize;
            long aheadPieces = Math.min(MAX_WINDOW_PIECES - 1,
                (aheadBytes + pieceSize - 1L) / pieceSize);
            long last = Math.min(lastFilePiece, focused + aheadPieces);
            for (long piece = focused; piece <= last; piece++)
                desired.putIfAbsent(Math.toIntExact(piece), (int)(piece - focused) * stepMs);
        }
        // Already verified data needs no deadline. Keep equal deadlines intact
        // so repeated reads don't postpone native time-critical requests.
        desired.entrySet().removeIf(entry -> target.available(entry.getKey()));
        for (int piece : applied.keySet())
            if (!desired.containsKey(piece)) target.resetDeadline(piece);
        for (Map.Entry<Integer, Integer> entry : desired.entrySet()) {
            Integer old = applied.get(entry.getKey());
            if (old == null || !old.equals(entry.getValue()))
                target.setDeadline(entry.getKey(), entry.getValue());
        }
        applied.clear();
        applied.putAll(desired);
    }

    boolean hasDeadlines() { return !applied.isEmpty(); }

    void clear() {
        blocking.clear();
        applied.clear();
        focused = -1;
        aheadBytes = AHEAD_BYTES;
        stepMs = STEP_MS;
        profileChanged = false;
    }
}
