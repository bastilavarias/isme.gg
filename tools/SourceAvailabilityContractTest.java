package gg.isme.tv;

import java.io.IOException;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

/** Network-free contract test; also compiled against the desktop resolver. */
public final class SourceAvailabilityContractTest {
    static void expect(String expected, String actual) {
        if (!expected.equals(actual)) throw new AssertionError(expected + " != " + actual);
    }
    public static void main(String[] args) {
        AtomicInteger visits = new AtomicInteger();
        expect("found", SourceProviders.inspect(p -> { visits.incrementAndGet(); return List.of(4); }, n -> n > 0, 1000));
        if (visits.get() != 1) throw new AssertionError("Must stop after the first positive response");
        expect("limited", SourceProviders.inspect(p -> List.of(0), n -> n > 0, 1000));
        expect("unavailable", SourceProviders.<Integer>inspect(p -> List.of(), n -> n > 0, 1000));
        expect("unverified", SourceProviders.<Integer>inspect(p -> {
            if (p == SourceProviders.Provider.TORRENTIO) throw new IOException("offline");
            return List.of();
        }, n -> n > 0, 1000));
        expect("found", SourceProviders.inspect(p -> {
            if (p == SourceProviders.Provider.TORRENTIO) throw new IOException("offline");
            return List.of(4);
        }, n -> n > 0, 1000));
        expect("unverified", SourceProviders.<Integer>inspect(p -> null, n -> n > 0, 1000));
        expect("unverified", SourceProviders.<Integer>inspect(p -> { throw new AssertionError("Expired budget must not query"); }, n -> n > 0, 0));
        long expired = SourceProviders.deadlineAfter(20);
        expect("unverified", SourceProviders.inspectUntil(p -> {
            while (System.nanoTime() < expired) Thread.onSpinWait();
            return List.of(4);
        }, n -> n > 0, expired));
        expect("unverified", SourceProviders.<Integer>inspect(p -> { throw new InterruptedException(); }, n -> n > 0, 1000));
        if (!Thread.interrupted()) throw new AssertionError("Interrupt must be preserved");
        System.out.println("PASS: availability status, partial failure, bounded lookup, cancellation");
    }
}
