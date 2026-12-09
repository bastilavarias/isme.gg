package gg.isme.desktop;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

/**
 * Ownership barrier for a retired playback cache. Only delete data after the
 * native session has stopped successfully. Disk-only failures can be retried;
 * a native stop failure cannot be treated as permission to delete.
 */
final class CacheRetirement {
    private final File directory;
    private final FutureTask<Boolean> completion;
    private volatile boolean nativeStopped;
    private boolean cleaned; // guarded by this after the first cleanup finishes

    private CacheRetirement(Runnable stopNative, File directory) {
        this.directory = directory;
        completion = new FutureTask<>(() -> {
            try {
                if (stopNative != null) stopNative.run();
                nativeStopped = true;
                return deleteTree(directory);
            } catch (RuntimeException | LinkageError failure) {
                return false;
            }
        });
        Thread worker = new Thread(completion, "isme-torrent-cleanup");
        worker.setDaemon(true);
        worker.start();
    }

    static CacheRetirement start(Runnable stopNative, File directory) {
        return new CacheRetirement(stopNative, directory);
    }

    // Call outside the engine lock. Multiple superseding starts may share
    // this barrier, but only one can retry disk deletion at a time.
    boolean awaitClean(long timeout, TimeUnit unit) throws Exception {
        if (completion.get(timeout, unit)) return true;
        synchronized (this) {
            if (!cleaned && nativeStopped) cleaned = deleteTree(directory);
            return cleaned;
        }
    }

    boolean isDone() { return completion.isDone(); }

    static boolean deleteTree(File file) {
        if (file == null) return true;
        try {
            // Do not traverse directory symlinks (including abandoned files).
            if (file.isDirectory() && !Files.isSymbolicLink(file.toPath())) {
                File[] children = file.listFiles();
                if (children == null) return false;
                for (File child : children)
                    if (!deleteTree(child)) return false;
            }
            Files.deleteIfExists(file.toPath());
            return true;
        } catch (IOException | SecurityException failure) {
            return false;
        }
    }
}
