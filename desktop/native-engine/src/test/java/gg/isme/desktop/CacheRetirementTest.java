package gg.isme.desktop;

import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

public final class CacheRetirementTest {
    private static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    // Deterministic simulation of a directory listing failure without relying
    // on OS-specific permissions or Windows open-file deletion behavior.
    private static final class RetryDirectory extends File {
        volatile boolean fail = true;
        RetryDirectory(Path path) { super(path.toString()); }
        @Override public File[] listFiles() { return fail ? null : super.listFiles(); }
    }

    @org.junit.jupiter.api.Test
    void ownershipAndRetry() throws Exception {
        Path root = Files.createTempDirectory("isme-cache-test");
        try {
            Path live = Files.createDirectory(root.resolve("live"));
            Path piece = Files.write(live.resolve("piece"), new byte[] {1, 2, 3});
            CountDownLatch entered = new CountDownLatch(1);
            CountDownLatch allowStop = new CountDownLatch(1);
            CacheRetirement retiring = CacheRetirement.start(() -> {
                entered.countDown();
                try {
                    if (!allowStop.await(5, TimeUnit.SECONDS)) throw new IllegalStateException("test timed out");
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    throw new IllegalStateException(e);
                }
            }, live.toFile());
            try {
                check(entered.await(2, TimeUnit.SECONDS), "native stop started");
                try {
                    retiring.awaitClean(10, TimeUnit.MILLISECONDS);
                    throw new AssertionError("admitted before native stop");
                } catch (TimeoutException expected) { }
                check(Files.exists(piece), "live bytes protected");
            } finally { allowStop.countDown(); }
            check(retiring.awaitClean(5, TimeUnit.SECONDS), "retired cache removed");
            check(!Files.exists(live), "directory reclaimed");

            Path failed = Files.createDirectory(root.resolve("failed"));
            Path protectedPiece = Files.write(failed.resolve("piece"), new byte[] {4});
            CacheRetirement blocked = CacheRetirement.start(() -> {
                throw new IllegalStateException("native stop failed");
            }, failed.toFile());
            check(!blocked.awaitClean(5, TimeUnit.SECONDS), "stop failure blocks admission");
            check(!blocked.awaitClean(5, TimeUnit.SECONDS), "never retry deletion after stop failure");
            check(Files.exists(protectedPiece), "failed native stop preserves bytes");

            Path stale = Files.createDirectory(root.resolve("stale"));
            Files.write(stale.resolve("piece"), new byte[] {5});
            RetryDirectory retry = new RetryDirectory(stale);
            CacheRetirement diskOnly = CacheRetirement.start(() -> {}, retry);
            check(!diskOnly.awaitClean(5, TimeUnit.SECONDS), "disk failure blocks admission");
            retry.fail = false;
            check(diskOnly.awaitClean(5, TimeUnit.SECONDS), "disk-only failure can recover");
            check(!Files.exists(stale), "retry removed stale cache");
            Files.createDirectory(stale);
            Path fresh = Files.write(stale.resolve("fresh"), new byte[] {6});
            check(diskOnly.awaitClean(5, TimeUnit.SECONDS), "successful retry memoized");
            check(Files.exists(fresh), "old retirement never deletes replacement");
            // Directory links must be unlinked, never traversed.
            Path external = Files.createDirectory(root.resolve("external"));
            Path keep = Files.write(external.resolve("keep"), new byte[] {7});
            Path link = root.resolve("link");
            boolean linked = false;
            try { Files.createSymbolicLink(link, external); linked = true; }
            catch (java.io.IOException | UnsupportedOperationException | SecurityException ignored) { }
            if (linked) {
                check(CacheRetirement.deleteTree(link.toFile()), "link removed");
                check(Files.exists(keep), "link target preserved");
            }
        } finally { CacheRetirement.deleteTree(root.toFile()); }
        System.out.println("CacheRetirementTest passed");
    }
}
