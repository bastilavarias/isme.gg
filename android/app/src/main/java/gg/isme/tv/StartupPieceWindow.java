package gg.isme.tv;

/** Bounded deadline window within a selected file (which can start mid-piece). */
final class StartupPieceWindow {
    static final long WINDOW_BYTES = 2L * 1024 * 1024;
    static final int MAX_PIECES = 8;
    static final int DEADLINE_STEP_MS = 250;
    static final int TAIL_DEADLINE_MS = MAX_PIECES * DEADLINE_STEP_MS + 500;
    static final long TAIL_BYTES = 512L * 1024;
    static final int MAX_TAIL_PIECES = 2;
    final int first, last;

    private StartupPieceWindow(int first, int last) {
        this.first = first;
        this.last = last;
    }

    static StartupPieceWindow at(long fileOffset, long fileSize, int pieceSize, long position) {
        return at(fileOffset, fileSize, pieceSize, position, WINDOW_BYTES);
    }

    static StartupPieceWindow at(long fileOffset, long fileSize, int pieceSize, long position, long windowBytes) {
        if (windowBytes <= 0 || fileOffset < 0 || fileSize <= 0 || pieceSize <= 0 || position < 0 || position >= fileSize)
            throw new IllegalArgumentException("Invalid selected file range");
        long absolute = Math.addExact(fileOffset, position);
        long end = Math.addExact(absolute, Math.min(windowBytes, fileSize - position) - 1);
        int first = Math.toIntExact(absolute / pieceSize);
        int last = Math.toIntExact(Math.min(end / pieceSize, (long)first + MAX_PIECES - 1));
        return new StartupPieceWindow(first, last);
    }

    // Some containers store indexes or headers at the end. This is a bounded
    // speculative hint, not a required readiness gate or a format parser.
    static boolean mayNeedTail(String filename) {
        String lower = filename.toLowerCase(java.util.Locale.ROOT);
        return lower.endsWith(".mp4") || lower.endsWith(".m4v") ||
            lower.endsWith(".mov") || lower.endsWith(".mkv") || lower.endsWith(".webm");
    }

    static StartupPieceWindow tail(long fileOffset, long fileSize, int pieceSize) {
        if (fileOffset < 0 || fileSize <= 0 || pieceSize <= 0)
            throw new IllegalArgumentException("Invalid selected file range");
        long lastByte = Math.addExact(fileOffset, fileSize - 1);
        long firstByte = Math.addExact(fileOffset, Math.max(0L, fileSize - TAIL_BYTES));
        int last = Math.toIntExact(lastByte / pieceSize);
        int first = Math.toIntExact(Math.max(firstByte / pieceSize, (long)last - MAX_TAIL_PIECES + 1));
        return new StartupPieceWindow(first, last);
    }

    boolean covers(int piece) { return piece >= first && piece <= last; }
}
