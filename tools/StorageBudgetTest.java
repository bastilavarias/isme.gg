package gg.isme.tv;

public final class StorageBudgetTest {
    private static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }
    public static void main(String[] args) {
        long m = StorageBudget.MIB;
        long small = 8 * 1024 * m, large = 128 * 1024 * m;
        check(StorageBudget.reserve(1024*m)==256*m,"minimum reserve");
        check(StorageBudget.reserve(large)==1024*m,"maximum reserve");
        check(!StorageBudget.canStart(0,small),"unknown free space");
        check(!StorageBudget.canStart(400*m,small),"low storage");
        check(StorageBudget.canStart(1024*m,small),"adequate startup");
        check(!StorageBudget.fits(2500*m,1500*m,small),"reject oversized file on TV");
        check(StorageBudget.fits(700*m,1500*m,small),"accept smaller file");
        check(StorageBudget.fits(7*1024*m,8790835200L,10411143160L),"7 GiB fits on test emulator");
        check(!StorageBudget.fits(7*1024*m,7*1024*m,small),"7 GiB needs reserve and write headroom");
        check(!StorageBudget.fits(0,1500*m,small),"invalid size");
        check(!StorageBudget.fits(1600*m,1500*m,small),"old guard double-counts allocated file");
        check(StorageBudget.fitsRemaining(1600*m,650*m,1500*m,small),"credit physical allocated bytes");
        check(!StorageBudget.fitsRemaining(1600*m,0,1500*m,small),"sparse file gets no credit");
        check(!StorageBudget.fitsRemaining(1600*m,1600*m,300*m,small),"preserve reserve even when file allocated");
        check(!StorageBudget.fitsRemaining(1600*m,-1,1500*m,small),"invalid allocation");
        check(!StorageBudget.fitsRemaining(0,100*m,1500*m,small),"invalid file size");
        check(StorageBudget.shouldStop(300*m,small),"reserve protection");
        check(!StorageBudget.shouldStop(1500*m,small),"healthy storage");
        System.out.println("StorageBudgetTest passed");
    }
}
