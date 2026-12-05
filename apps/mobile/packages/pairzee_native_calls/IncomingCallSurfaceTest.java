package app.pairzee.pairzee;

public final class IncomingCallSurfaceTest {
    public static void main(String[] args) {
        check(0L, 0L, 0L);
        check(0L, 4_999L, 5_000L);
        check(1L, 5_001L, 5_000L);
        check(45_000L, 100_000L, 5_000L);
        check(30_000L, 35_000L, 5_000L);
        System.out.println("5 ring deadline assertions passed");
    }
    private static void check(long expected, long expiresAt, long now) {
        long actual = IncomingCallSurface.remainingRingMs(expiresAt, now);
        if (expected != actual) throw new AssertionError("Expected " + expected + ", got " + actual);
    }
}
