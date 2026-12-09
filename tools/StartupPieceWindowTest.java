package gg.isme.tv;

public final class StartupPieceWindowTest {
    private static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }
    public static void main(String[] args) {
        int mib = 1024 * 1024;
        StartupPieceWindow aligned = StartupPieceWindow.at(0, 100L*mib, mib, 0);
        check(aligned.first == 0 && aligned.last == 1, "2 MiB window");
        StartupPieceWindow unaligned = StartupPieceWindow.at(3L*mib+512, 4L*mib, mib, 0);
        check(unaligned.first == 3 && unaligned.last == 5, "file offset inside piece");
        StartupPieceWindow tiny = StartupPieceWindow.at(100, 200, mib, 0);
        check(tiny.first == 0 && tiny.last == 0, "small file");
        StartupPieceWindow bounded = StartupPieceWindow.at(0, 100L*mib, 16*1024, 0);
        check(bounded.first == 0 && bounded.last == 7, "8 piece cap");
        StartupPieceWindow end = StartupPieceWindow.at(2L*mib, 3L*mib, mib, 3L*mib-1);
        check(end.first == 4 && end.last == 4, "EOF boundary");
        StartupPieceWindow large = StartupPieceWindow.at(5L*1024*mib, 7L*1024*mib, mib, 6L*1024*mib);
        check(large.first == 11264 && large.last == 11265, "64-bit offset");
        check(aligned.covers(1) && !aligned.covers(2), "coverage");
        try { StartupPieceWindow.at(0, 100, mib, 100); throw new AssertionError("EOF accepted"); }
        catch (IllegalArgumentException expected) {}
        StartupPieceWindow tail = StartupPieceWindow.tail(70L*16*mib, 1197245692L, 16*mib);
        check(tail.first == 141 && tail.last == 141, "large-piece end read");
        StartupPieceWindow boundary = StartupPieceWindow.tail(0, 10L*mib+128, mib);
        check(boundary.first == 9 && boundary.last == 10, "tail crosses boundary");
        StartupPieceWindow tinyTail = StartupPieceWindow.tail(100, 200, mib);
        check(tinyTail.first == tiny.first && tinyTail.last == tiny.last, "short file overlap");
        StartupPieceWindow cappedTail = StartupPieceWindow.tail(0, 10L*mib, 16*1024);
        check(cappedTail.last - cappedTail.first + 1 == 2, "tail piece cap");
        StartupPieceWindow offsetTail = StartupPieceWindow.tail(5L*1024*mib+512, 3L*mib, mib);
        check(offsetTail.first == 5122 && offsetTail.last == 5123, "64-bit unaligned tail");
        check(StartupPieceWindow.mayNeedTail("fixture.MP4") &&
              StartupPieceWindow.mayNeedTail("fixture.mkv") &&
              !StartupPieceWindow.mayNeedTail("fixture.txt"), "container hints");
        try { StartupPieceWindow.tail(0, 0, mib); throw new AssertionError("empty tail accepted"); }
        catch (IllegalArgumentException expected) {}
        StartupPieceWindow slow = StartupPieceWindow.at(0, 100L*mib, 16*mib, 0, 2L*mib);
        StartupPieceWindow fast = StartupPieceWindow.at(0, 100L*mib, 16*mib, 0, 32L*mib);
        check(slow.first == 0 && slow.last == 0, "slow large-piece startup");
        check(fast.first == 0 && fast.last == 1, "two large pieces with sufficient throughput");
        StartupPieceWindow adaptiveEnd = StartupPieceWindow.at(0, 20L*mib, 16*mib, 16L*mib, 32L*mib);
        check(adaptiveEnd.first == 1 && adaptiveEnd.last == 1, "adaptive EOF clamp");
        System.out.println("StartupPieceWindowTest passed");
    }
}
