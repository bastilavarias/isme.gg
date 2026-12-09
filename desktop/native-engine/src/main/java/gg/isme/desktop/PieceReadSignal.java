package gg.isme.desktop;

/**
 * Session-local notification bridge. Native callbacks never acquire the engine
 * lock or perform JNI reads. A version snapshot taken before havePiece()
 * prevents a completion between the check and wait from being lost.
 * Stripes bound memory; collisions are harmless because readers re-check.
 */
final class PieceReadSignal {
    static final long WATCHDOG_MS = 500;
    static final long POLL_MS = 125;
    private final Slot[] slots = new Slot[32];

    private static final class Slot {
        long version;
    }

    PieceReadSignal() {
        for (int i = 0; i < slots.length; i++) slots[i] = new Slot();
    }

    private Slot slot(int piece) { return slots[piece & (slots.length - 1)]; }

    long snapshot(int piece) {
        Slot slot = slot(piece);
        synchronized (slot) { return slot.version; }
    }

    void pieceFinished(int piece) {
        Slot slot = slot(piece);
        synchronized (slot) {
            slot.version++;
            slot.notifyAll();
        }
    }

    void wakeAll() {
        for (Slot slot : slots) {
            synchronized (slot) {
                slot.version++;
                slot.notifyAll();
            }
        }
    }

    // A notification is only a hint. Timeout, collision or spurious wakeup
    // all return to the caller's verified-piece and generation checks.
    boolean awaitChange(int piece, long observed, long timeoutMs) throws InterruptedException {
        Slot slot = slot(piece);
        synchronized (slot) {
            if (slot.version == observed && timeoutMs > 0) slot.wait(timeoutMs);
            return slot.version != observed;
        }
    }

    static void await(PieceReadSignal signal, int piece, long observed, long remainingMs)
            throws InterruptedException {
        if (remainingMs <= 0) return;
        if (signal == null) {
            Thread.sleep(Math.min(POLL_MS, remainingMs));
        } else {
            signal.awaitChange(piece, observed, Math.min(WATCHDOG_MS, remainingMs));
        }
    }
}
