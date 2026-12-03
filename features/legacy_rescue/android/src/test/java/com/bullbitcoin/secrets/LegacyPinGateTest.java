package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.Test;

/**
 * The historical gate: three free comparisons, then a counted cooldown, and a
 * locked gate that never looks at the guess.
 */
public class LegacyPinGateTest {
    private static final long SECOND = 1000L;
    private static final String PIN = "1234";

    private final LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
    private final LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();

    private LegacyPinGate gate() throws Exception {
        return new LegacyPinGate(new LegacyPinThrottle(store, clock));
    }

    @Test
    public void aCorrectPinIsAcceptedAndResetsTheBudget() throws Exception {
        LegacyPinGate gate = gate();
        gate.seed(0, 0);

        LegacyPinGate.Status status = gate.authorize(PIN, PIN);

        assertEquals(LegacyPinGate.Status.AUTHORIZED, status);
        assertEquals(0, gate.failedAttempts());
    }

    @Test
    public void anyPinTheStoreHoldsOpensItAndAWrongGuessIsCountedOnce() throws Exception {
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        java.util.List<String> stored = java.util.List.of(PIN, "9999");

        assertEquals(LegacyPinGate.Status.REJECTED, gate.authorizeAny(stored, "0000"));
        assertEquals(1, gate.failedAttempts());
        assertEquals(LegacyPinGate.Status.AUTHORIZED, gate.authorizeAny(stored, "9999"));
        assertEquals(0, gate.failedAttempts());
        assertEquals(LegacyPinGate.Status.AUTHORIZED, gate.authorizeAny(stored, PIN));
        assertEquals(LegacyPinGate.Status.NOT_REQUIRED,
                gate.authorizeAny(java.util.List.of(), "0000"));
    }

    @Test
    public void aCorrectPinAfterFailuresResetsTheCounter() throws Exception {
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        gate.authorize(PIN, "0000");
        gate.authorize(PIN, "1111");
        assertEquals(2, gate.failedAttempts());

        assertEquals(LegacyPinGate.Status.AUTHORIZED, gate.authorize(PIN, PIN));

        assertEquals(0, gate.failedAttempts());
        assertEquals(0, gate.remainingMillis());
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aWrongPinIsRejectedAndIsPersisted() throws Exception {
        LegacyPinGate gate = gate();
        gate.seed(0, 0);

        LegacyPinGate.Status status = gate.authorize(PIN, "0000");

        assertEquals(LegacyPinGate.Status.REJECTED, status);
        assertEquals(1, gate.failedAttempts());
        assertEquals(1, store.state.failedAttempts);
    }

    @Test
    public void theFirstThreeFailuresAreFreeAndTheFourthStartsThirtySeconds() throws Exception {
        LegacyPinGate gate = gate();
        gate.seed(0, 0);

        for (int attempt = 1; attempt <= 3; attempt++) {
            assertEquals(LegacyPinGate.Status.REJECTED, gate.authorize(PIN, "0000"));
            assertEquals(0, gate.remainingMillis());
        }

        assertEquals(LegacyPinGate.Status.LOCKED, gate.authorize(PIN, "0000"));
        assertEquals(30 * SECOND, gate.remainingMillis());
    }

    @Test
    public void aLockedGateNeverComparesTheGuess() throws Exception {
        AtomicBoolean compared = new AtomicBoolean();
        // The matcher is the thing that must not run: a cooldown must not be
        // probeable, not merely answered the same way.
        LegacyPinGate gate = new LegacyPinGate(
                new LegacyPinThrottle(store, clock),
                (stored, candidate) -> {
                    compared.set(true);
                    return false;
                });
        // Five historical failures left the old app locked out.
        gate.seed(5, 0);
        assertTrue(gate.remainingMillis() > 0);

        assertEquals(LegacyPinGate.Status.LOCKED, gate.authorize(PIN, PIN));

        assertFalse(compared.get());
        // Five historical failures are two paid ones: sixty seconds.
        assertEquals(60 * SECOND, gate.remainingMillis());
        // A refused attempt does not extend the wait, and still does not compare.
        assertEquals(LegacyPinGate.Status.LOCKED, gate.authorize(PIN, PIN));
        assertEquals(60 * SECOND, gate.remainingMillis());
        assertFalse(compared.get());
    }

    @Test
    public void theCooldownEndsWithTimeAndThenThePinCanBeAccepted() throws Exception {
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        for (int attempt = 1; attempt <= 4; attempt++) gate.authorize(PIN, "0000");
        assertEquals(30 * SECOND, gate.remainingMillis());

        clock.now += 30 * SECOND;

        assertEquals(LegacyPinGate.Status.AUTHORIZED, gate.authorize(PIN, PIN));
    }

    @Test
    public void aHistoricalCounterBeyondTheFreeAttemptsLocksFromTheStart() throws Exception {
        LegacyPinGate gate = gate();

        // Six failures on the old build are three free and three paid.
        gate.seed(6, 0);

        assertEquals(90 * SECOND, gate.remainingMillis());
        assertEquals(LegacyPinGate.Status.LOCKED, gate.authorize(PIN, PIN));
    }

    @Test
    public void aPersistedDeadlineSurvivesARestart() throws Exception {
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        for (int attempt = 1; attempt <= 4; attempt++) gate.authorize(PIN, "0000");

        // A second engine or a new process builds a fresh gate over the same store.
        LegacyPinGate restarted = gate();
        restarted.seed(0, 0);

        assertEquals(4, restarted.failedAttempts());
        assertEquals(30 * SECOND, restarted.remainingMillis());
        assertEquals(LegacyPinGate.Status.LOCKED, restarted.authorize(PIN, PIN));
    }

    @Test
    public void aMissingHistoricalPinNeedsNoComparison() throws Exception {
        LegacyPinGate gate = new LegacyPinGate(
                new LegacyPinThrottle(store, clock), (stored, candidate) -> {
                    throw new AssertionError("there was no stored PIN to compare");
                });

        assertEquals(LegacyPinGate.Status.NOT_REQUIRED, gate.authorize(null, ""));
    }

    @Test
    public void anUncountableAttemptFailsClosed() throws Exception {
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        store.failSaves = true;

        assertEquals(LegacyPinGate.Status.FAILED, gate.authorize(PIN, PIN));
    }

    @Test
    public void anAcceptedComparisonResetsTheFailureCount() throws Exception {
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        LegacyPinGate gate = new LegacyPinGate(
                new LegacyPinThrottle(store, clock), (stored, candidate) -> {
                    entered.countDown();
                    try {
                        release.await(10, TimeUnit.SECONDS);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                    }
                    return LegacyPinGate.constantTimeEquals(stored, candidate);
                });
        gate.seed(3, 0);

        Thread worker = new Thread(() -> gate.authorize(PIN, PIN));
        worker.start();
        assertTrue(entered.await(10, TimeUnit.SECONDS));
        // A lock or detach may land while this comparison is still running.
        // The plugin's generation check withholds its answer independently;
        // the gate records the matched comparison it was allowed to complete.
        release.countDown();
        worker.join(10_000);

        assertEquals(0, gate.failedAttempts());
    }

    @Test
    public void comparisonIsConstantTimeForEqualLengthsAndRejectsNull() {
        assertTrue(LegacyPinGate.constantTimeEquals(PIN, PIN));
        assertTrue(LegacyPinGate.constantTimeEquals("", ""));
        assertFalse(LegacyPinGate.constantTimeEquals(PIN, "1235"));
        assertFalse(LegacyPinGate.constantTimeEquals(PIN, "123"));
        assertFalse(LegacyPinGate.constantTimeEquals(PIN, "12345"));
        assertFalse(LegacyPinGate.constantTimeEquals(null, PIN));
        assertFalse(LegacyPinGate.constantTimeEquals(PIN, null));
        assertFalse(LegacyPinGate.constantTimeEquals(null, null));
    }
}
