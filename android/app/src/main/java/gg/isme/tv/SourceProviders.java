package gg.isme.tv;

import java.io.IOException;
import java.net.URI;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

/** Discovery priority and parallel fan-out. Optional configured microservice runs first. */
final class SourceProviders {
    private static volatile String configuredBaseUrl = "";

    static void configureBaseUrl(String raw) {
        if (raw == null) { configuredBaseUrl = ""; return; }
        String trimmed = raw.trim();
        while (trimmed.endsWith("/")) trimmed = trimmed.substring(0, trimmed.length() - 1);
        if (trimmed.isEmpty()) { configuredBaseUrl = ""; return; }
        try {
            URI uri = URI.create(trimmed);
            if ("https".equalsIgnoreCase(uri.getScheme()) && uri.getHost() != null && !uri.getHost().isEmpty()) {
                configuredBaseUrl = trimmed;
                return;
            }
        } catch (IllegalArgumentException ignored) {}
        configuredBaseUrl = "";
    }

    static String sourcesBaseUrl() { return configuredBaseUrl; }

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

    /** Query all providers concurrently within deadline and merge non-empty results. */
    static <T> List<T> parallelAll(Lookup<T> lookup, long deadline) throws Exception {
        Provider[] providers = Provider.values();
        ExecutorService pool = Executors.newFixedThreadPool(providers.length, r -> {
            Thread t = new Thread(r, "isme-source-fanout");
            t.setDaemon(true);
            return t;
        });
        try {
            List<Future<List<T>>> futures = new ArrayList<>(providers.length);
            for (Provider provider : providers) {
                futures.add(pool.submit((Callable<List<T>>) () -> lookup.resolve(provider)));
            }
            List<T> merged = new ArrayList<>();
            boolean responded = false;
            for (Future<List<T>> future : futures) {
                if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
                long remainingMs = deadline == 0 ? 6000L
                    : Math.max(1L, TimeUnit.NANOSECONDS.toMillis(deadline - System.nanoTime()));
                if (deadline != 0 && System.nanoTime() >= deadline) {
                    future.cancel(true);
                    continue;
                }
                try {
                    List<T> rows = future.get(remainingMs, TimeUnit.MILLISECONDS);
                    responded = true;
                    if (rows != null && !rows.isEmpty()) merged.addAll(rows);
                } catch (InterruptedException e) {
                    Thread.currentThread().interrupt();
                    throw e;
                } catch (Exception unavailable) {
                    future.cancel(true);
                }
            }
            if (!merged.isEmpty()) return merged;
            if (!responded) throw new IOException("Media source providers unavailable");
            return Collections.emptyList();
        } finally {
            pool.shutdownNow();
        }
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
