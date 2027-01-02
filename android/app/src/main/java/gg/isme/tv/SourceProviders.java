package gg.isme.tv;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** Fixed discovery priority. Playback may continue past weak results; offline discovery retains firstAvailable. */
final class SourceProviders {
    enum Provider {
        TORRENTIO("https://torrentio.strem.fun"),
        MEDIAFUSION("https://mediafusionfortheweebs.midnightignite.me"),
        COMET("https://comet.feels.legal"),
        PEERFLIX("https://peerflix.mov");

        final String base;
        Provider(String base) { this.base = base; }
    }

    interface Lookup<T> {
        List<T> resolve(Provider provider) throws Exception;
    }

    static <T> List<T> firstAvailable(Lookup<T> lookup) throws Exception {
        boolean responded = false;
        for (Provider provider : Provider.values()) {
            if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
            try {
                List<T> sources = lookup.resolve(provider);
                if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
                responded = true;
                if (sources != null && !sources.isEmpty()) return sources;
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw e;
            } catch (Exception unavailable) {
                // A network error, rate limit or invalid response must not
                // prevent the next independent provider from being tried.
            }
        }
        if (!responded) throw new IOException("Media source providers unavailable");
        return Collections.emptyList();
    }

    /** Playback discovery may continue past a weak result. A missing seed
     * count is not proof of failure; keep the first nonempty list as fallback.
     * The caller bounds each request by the same deadline. */
    static <T> List<T> firstViable(Lookup<T> lookup, java.util.function.Predicate<T> viable,
                                    long deadline) throws Exception {
        List<T> weak = Collections.emptyList();
        boolean responded = false;
        for (Provider provider : Provider.values()) {
            if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
            if (System.nanoTime() >= deadline) break;
            try {
                List<T> rows = lookup.resolve(provider);
                if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
                responded = true;
                if (rows == null || rows.isEmpty()) continue;
                if (rows.stream().anyMatch(viable)) return rows;
                if (weak.isEmpty()) weak = rows;
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw e;
            } catch (Exception unavailable) { /* Try the next provider within budget. */ }
        }
        if (!weak.isEmpty()) return weak;
        if (!responded) throw new IOException("Media source providers unavailable");
        return Collections.emptyList();
    }

    /**
     * Fan out to the top {@code parallelCount} providers concurrently within a bounded budget
     * so sources that intermittently drop out of one scraper are merged from another.
     * Falls back sequentially to remaining providers if the parallel batch yields no rows.
     */
    static <T> List<List<T>> mergeTopProviders(Lookup<T> lookup, int parallelCount,
                                               long parallelBudgetMs, long deadline) throws Exception {
        Provider[] all = Provider.values();
        int batch = Math.max(1, Math.min(parallelCount, all.length));
        @SuppressWarnings("unchecked")
        final List<T>[] results = new List[batch];
        final AtomicBoolean anyResponded = new AtomicBoolean(false);
        final CountDownLatch latch = new CountDownLatch(batch);
        final List<Thread> threads = new ArrayList<>(batch);

        for (int i = 0; i < batch; i++) {
            final int idx = i;
            final Provider provider = all[i];
            Thread worker = new Thread(() -> {
                try {
                    List<T> rows = lookup.resolve(provider);
                    anyResponded.set(true);
                    if (rows != null && !rows.isEmpty()) {
                        results[idx] = rows;
                    }
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                } catch (Exception ignored) {
                    // One provider failing must not block merging from peers.
                } finally {
                    latch.countDown();
                }
            }, "isme-provider-" + provider.name().toLowerCase(java.util.Locale.ROOT));
            worker.setDaemon(true);
            threads.add(worker);
            worker.start();
        }

        long waitMs = parallelBudgetMs;
        if (deadline != 0) {
            long remainingMs = TimeUnit.NANOSECONDS.toMillis(deadline - System.nanoTime());
            waitMs = Math.max(1L, Math.min(waitMs, remainingMs));
        }
        try {
            latch.await(waitMs, TimeUnit.MILLISECONDS);
        } catch (InterruptedException e) {
            for (Thread t : threads) t.interrupt();
            Thread.currentThread().interrupt();
            throw e;
        }
        for (Thread t : threads) {
            if (t.isAlive()) t.interrupt();
        }

        List<List<T>> merged = new ArrayList<>();
        for (int i = 0; i < batch; i++) {
            if (results[i] != null && !results[i].isEmpty()) {
                merged.add(results[i]);
            }
        }
        if (!merged.isEmpty()) return merged;

        // Parallel batch returned empty or failed: fall back sequentially through remaining providers.
        boolean responded = anyResponded.get();
        for (int i = batch; i < all.length; i++) {
            if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
            if (deadline != 0 && System.nanoTime() >= deadline) break;
            try {
                List<T> rows = lookup.resolve(all[i]);
                if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
                responded = true;
                if (rows != null && !rows.isEmpty()) {
                    merged.add(rows);
                    return merged;
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw e;
            } catch (Exception ignored) { /* Try next fallback provider. */ }
        }
        if (!responded) throw new IOException("Media source providers unavailable");
        return Collections.emptyList();
    }

    // Metadata-only inspection. An incomplete provider scan is never a negative result.
    static <T> String inspect(Lookup<T> lookup, java.util.function.Predicate<T> reportedSeed,
                              long budgetMillis) {
        return inspectUntil(lookup, reportedSeed, deadlineAfter(budgetMillis));
    }

    static long deadlineAfter(long millis) {
        return System.nanoTime() + java.util.concurrent.TimeUnit.MILLISECONDS.toNanos(millis);
    }

    static int remainingTimeout(long deadline, int maximumMillis) throws java.io.IOException {
        if (deadline == 0) return maximumMillis;
        long remaining = deadline - System.nanoTime();
        if (remaining <= 0 || Thread.currentThread().isInterrupted())
            throw new java.io.InterruptedIOException("Discovery deadline exceeded or interrupted");
        return (int) Math.max(1, Math.min(maximumMillis,
            java.util.concurrent.TimeUnit.NANOSECONDS.toMillis(remaining)));
    }

    static <T> String inspectUntil(Lookup<T> lookup, java.util.function.Predicate<T> reportedSeed,
                                   long deadline) {
        boolean incomplete = false;
        for (Provider provider : Provider.values()) {
            if (Thread.currentThread().isInterrupted() || System.nanoTime() >= deadline) return "unverified";
            try {
                List<T> rows = lookup.resolve(provider);
                if (Thread.currentThread().isInterrupted() || System.nanoTime() >= deadline) return "unverified";
                if (rows == null) { incomplete = true; continue; }
                if (!rows.isEmpty()) return rows.stream().anyMatch(reportedSeed) ? "found" : "limited";
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return "unverified";
            } catch (Exception e) { incomplete = true; }
        }
        return incomplete ? "unverified" : "unavailable";
    }

    private SourceProviders() {}
}
