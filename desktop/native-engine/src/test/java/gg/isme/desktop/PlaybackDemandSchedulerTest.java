package gg.isme.desktop;

import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

public final class PlaybackDemandSchedulerTest {
    private static final int MIB = 1024 * 1024;
    private static final class Fake implements PlaybackDemandScheduler.Target {
        final Map<Integer,Integer> deadlines = new HashMap<>();
        final Set<Integer> verified = new HashSet<>();
        int changes;
        public boolean available(int piece) { return verified.contains(piece); }
        public void setDeadline(int piece, int ms) { deadlines.put(piece, ms); changes++; }
        public void resetDeadline(int piece) { deadlines.remove(piece); changes++; }
    }
    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
    @org.junit.jupiter.api.Test
    void demandWindows() {
        PlaybackDemandScheduler scheduler = new PlaybackDemandScheduler();
        Fake target = new Fake();
        Object a = new Object(), b = new Object();
        long size = 100L * MIB;
        target.verified.add(1);
        scheduler.request(a, 0, size, MIB, 0, target);
        check(target.deadlines.get(0) == 0, "blocking deadline");
        check(!target.deadlines.containsKey(1), "skip verified pieces");
        check(target.deadlines.get(4) == 1000, "bounded forward hints");
        int changes = target.changes;
        scheduler.request(a, 0, size, MIB, 123, target);
        scheduler.release(a, 0, size, MIB, target);
        scheduler.request(a, 0, size, MIB, 456, target);
        check(target.changes == changes, "same piece must not churn deadlines");
        scheduler.request(b, 0, size, MIB, 90L * MIB, target);
        check(target.deadlines.get(0) == 0 && target.deadlines.get(90) == 0, "both readers remain blocking");
        check(!target.deadlines.containsKey(4), "obsolete speculative hint cleared");
        scheduler.release(b, 0, size, MIB, target);
        check(target.deadlines.get(0) == 0 && !target.deadlines.containsKey(90), "return focus to active reader");
        scheduler.request(a, 0, size, MIB, size - 1, target);
        check(target.deadlines.size() == 1 && target.deadlines.containsKey(99), "EOF clamp");
        scheduler.clear();
        target.deadlines.clear();
        target.verified.clear();
        scheduler.request(a, 5L * 1024 * MIB + 512, 8L * MIB, 16 * 1024, 0, target);
        check(target.deadlines.size() == 8, "small piece cap");
        check(target.deadlines.get(327680) == 0, "large absolute offset");
        scheduler.clear();
        target.deadlines.clear();
        scheduler.request(a, 512, 200, MIB, 199, target);
        check(target.deadlines.size() == 1 && target.deadlines.containsKey(0), "short unaligned file");
        try {
            scheduler.request(a, 0, 10, MIB, 10, target);
            throw new AssertionError("EOF accepted");
        } catch (IllegalArgumentException expected) { }
        // Large pieces: never confuse decoder byte requests with hash units.
        check(PlaybackDemandScheduler.startupBytes(16*MIB, MIB) == 2L*MIB, "slow large-piece startup stays narrow");
        check(PlaybackDemandScheduler.startupBytes(16*MIB, 4*MIB) == 32L*MIB, "fast large-piece startup prepares second piece");
        check(PlaybackDemandScheduler.startupBytes(64*MIB, 32*MIB) == 32L*MIB, "startup speculation capped");
        check(PlaybackDemandScheduler.runtimeBytes(16*MIB, 0, true) == 4L*MIB, "unknown rate baseline");
        check(PlaybackDemandScheduler.runtimeBytes(16*MIB, 16*MIB, false) == 32L*MIB, "fast runtime cap");
        check(PlaybackDemandScheduler.runtimeBytes(4*MIB, 4*MIB, true) == 8L*MIB, "urgent narrows window");
        check(PlaybackDemandScheduler.runtimeBytes(4*MIB, 4*MIB, false) == 16L*MIB, "healthy read-ahead");
        scheduler.clear();
        target.deadlines.clear();
        scheduler.configure(16*MIB, MIB, true);
        scheduler.request(a, 0, 256L*MIB, 16*MIB, 0, target);
        check(target.deadlines.size() == 2 && target.deadlines.get(0) == 0 &&
            target.deadlines.get(1) == 4000, "slow large-piece deadlines");
        changes = target.changes;
        scheduler.configure(16*MIB, MIB+1, true);
        scheduler.request(a, 0, 256L*MIB, 16*MIB, 32, target);
        check(target.changes == changes, "rate jitter in same tier does not churn");
        scheduler.configure(16*MIB, 16*MIB, false);
        scheduler.request(a, 0, 256L*MIB, 16*MIB, 64, target);
        check(target.deadlines.size() == 3 && target.deadlines.get(0) == 0 &&
            target.deadlines.get(2) == 1000, "profile expansion within same piece");
        scheduler.configure(16*MIB, MIB, true);
        scheduler.request(a, 0, 256L*MIB, 16*MIB, 128, target);
        check(!target.deadlines.containsKey(2), "obsolete speculative deadline reset");
        scheduler.request(b, 0, 256L*MIB, 16*MIB, 128L*MIB, target);
        check(target.deadlines.get(0) == 0 && target.deadlines.get(8) == 0, "retain simultaneous blocking reads");
        System.out.println("PlaybackDemandSchedulerTest passed");
    }
}
