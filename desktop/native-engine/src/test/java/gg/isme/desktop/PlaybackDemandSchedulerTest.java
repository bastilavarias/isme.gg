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
        System.out.println("PlaybackDemandSchedulerTest passed");
    }
}
