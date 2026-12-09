package gg.isme.desktop;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

public final class PieceReadSignalTest {
    private static void check(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
    }

    private static void checkWake(PieceReadSignal signal, int piece, boolean cancel) throws Exception {
        long observed = signal.snapshot(piece);
        CountDownLatch entered = new CountDownLatch(1);
        FutureTask<Boolean> waiting = new FutureTask<>(() -> {
            entered.countDown();
            return signal.awaitChange(piece, observed, 5000);
        });
        Thread reader = new Thread(waiting, "test-piece-reader");
        reader.setDaemon(true);
        reader.start();
        try {
            check(entered.await(2, TimeUnit.SECONDS), "reader started");
            if (cancel) signal.wakeAll(); else signal.pieceFinished(piece);
            check(waiting.get(2, TimeUnit.SECONDS), "reader woke from notification");
        } finally {
            reader.interrupt();
            reader.join(1000);
        }
    }

    @org.junit.jupiter.api.Test
    void notificationLifecycle() throws Exception {
        PieceReadSignal signal = new PieceReadSignal();
        int piece = 3;
        long observed = signal.snapshot(piece);
        signal.pieceFinished(piece);
        check(signal.awaitChange(piece, observed, 0), "completion before wait not lost");
        observed = signal.snapshot(piece);
        signal.pieceFinished(4);
        check(!signal.awaitChange(piece, observed, 1), "unrelated stripe is not signaled");
        checkWake(signal, piece, false);
        checkWake(signal, 200, true);
        long oldSession = signal.snapshot(piece);
        PieceReadSignal replacement = new PieceReadSignal();
        replacement.pieceFinished(piece);
        check(!signal.awaitChange(piece, oldSession, 1), "sessions isolated");
        // A dropped alert returns control for a verified-piece recheck.
        check(!signal.awaitChange(piece, signal.snapshot(piece), 1), "timeout recheck");
        PieceReadSignal.await(null, piece, 0, 1);
        check(PieceReadSignal.WATCHDOG_MS > PieceReadSignal.POLL_MS, "bounded fallback");
        System.out.println("PieceReadSignalTest passed");
    }
}
