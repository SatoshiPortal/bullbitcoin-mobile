package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

/** The historical attempt budget: three free guesses, then thirty seconds each. */
public class LegacyPinThrottleTest {
    private static final long SECOND = 1000L;

    @Test
    public void threeAttemptsAreFreeAndEveryFurtherOneAddsThirtySeconds() {
        assertEquals(0, LegacyPinPolicy.cooldownMillis(0));
        assertEquals(0, LegacyPinPolicy.cooldownMillis(1));
        assertEquals(0, LegacyPinPolicy.cooldownMillis(3));
        assertEquals(30 * SECOND, LegacyPinPolicy.cooldownMillis(4));
        assertEquals(60 * SECOND, LegacyPinPolicy.cooldownMillis(5));
        assertEquals(90 * SECOND, LegacyPinPolicy.cooldownMillis(6));
    }

    @Test
    public void seedingStartsTheHistoricalCooldownOnceAndNeverRestartsIt() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
        LegacyPinThrottle throttle = new LegacyPinThrottle(store, clock);

        // Six historical failures: three free, three paid, ninety seconds.
        throttle.seedOnce(6, 0);
        assertEquals(6, throttle.failedAttempts());
        assertEquals(90 * SECOND, throttle.remainingMillis());
        assertEquals(1, store.saves);

        clock.now += 60 * SECOND;
        assertEquals(30 * SECOND, throttle.remainingMillis());

        // A later preparation must not extend a wait that is already running,
        // nor adopt a different counter after the first seeding.
        throttle.seedOnce(20, 0);
        assertEquals(6, throttle.failedAttempts());
        assertEquals(30 * SECOND, throttle.remainingMillis());
        assertEquals(1, store.saves);
    }

    @Test
    public void seedingAdoptsAPersistedDeadlineThatIsStillInTheFuture() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
        LegacyPinThrottle throttle = new LegacyPinThrottle(store, clock);

        throttle.seedOnce(1, clock.now + 5 * SECOND);

        assertEquals(1, throttle.failedAttempts());
        assertEquals(5 * SECOND, throttle.remainingMillis());
        assertTrue(throttle.isLocked());
    }

    @Test
    public void seedingIgnoresAnExpiredDeadlineAndFreeAttempts() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
        LegacyPinThrottle throttle = new LegacyPinThrottle(store, clock);

        throttle.seedOnce(3, 1);

        assertEquals(3, throttle.failedAttempts());
        assertEquals(0, throttle.remainingMillis());
        assertFalse(throttle.isLocked());
    }

    @Test
    public void aFailureIsCountedBeforeItIsBelieved() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
        LegacyPinThrottle throttle = new LegacyPinThrottle(store, clock);
        throttle.seedOnce(0, 0);

        throttle.recordFailure();
        throttle.recordFailure();
        throttle.recordFailure();
        assertEquals(0, throttle.remainingMillis());
        throttle.recordFailure();
        assertEquals(30 * SECOND, throttle.remainingMillis());

        // A new instance sees exactly what the store holds: a restart keeps the lock.
        LegacyPinThrottle restarted = new LegacyPinThrottle(store, clock);
        assertEquals(4, restarted.failedAttempts());
        assertEquals(30 * SECOND, restarted.remainingMillis());
    }

    @Test
    public void onlyASuccessResetsTheCounterAndItStaysReset() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
        LegacyPinThrottle throttle = new LegacyPinThrottle(store, clock);
        throttle.seedOnce(5, 0);

        throttle.recordSuccess();

        assertEquals(0, throttle.failedAttempts());
        assertEquals(0, throttle.remainingMillis());
        LegacyPinThrottle restarted = new LegacyPinThrottle(store, clock);
        assertEquals(0, restarted.failedAttempts());
        // A reset is not an invitation to re-seed the historical counter.
        restarted.seedOnce(5, 0);
        assertEquals(0, restarted.failedAttempts());
    }

    @Test
    public void theCounterSaturatesInsteadOfWrappingToAFreeBudget() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
        // A counter as high as the persisted integer allows, with the wait it
        // started already over: the next failure must not wrap to a negative
        // number, which the policy would read as no cooldown at all.
        store.state = new LegacyPinThrottle.State(
                LegacyPinThrottle.MAX_ATTEMPTS, clock.now + 30 * SECOND, true);
        LegacyPinThrottle throttle = new LegacyPinThrottle(store, clock);
        clock.now += 31 * SECOND;

        throttle.recordFailure();

        assertEquals(LegacyPinThrottle.MAX_ATTEMPTS, throttle.failedAttempts());
        assertTrue(throttle.remainingMillis() > 0);
        assertTrue(throttle.isLocked());
    }

    @Test
    public void seedingRejectsANegativeHistoricalBudgetInsteadOfClampingIt() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
        LegacyPinThrottle throttle = new LegacyPinThrottle(store, clock);

        for (long[] historical : new long[][] {{-1, 0}, {4, -1}}) {
            try {
                throttle.seedOnce((int) historical[0], historical[1]);
                fail("a negative historical budget must be refused, not clamped to zero");
            } catch (LegacyThrottleException expected) {
                assertEquals("throttle", expected.code);
            }
        }
        assertEquals(0, store.saves);
        assertFalse(store.state.seeded);
    }

    @Test
    public void aDamagedPersistedRecordRefusesToCompare() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        for (LegacyPinThrottle.State damaged : new LegacyPinThrottle.State[] {
                new LegacyPinThrottle.State(-1, 0, true),
                new LegacyPinThrottle.State(4, -1000, true)}) {
            LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
            store.state = damaged;
            try {
                new LegacyPinThrottle(store, clock);
                fail("a damaged record must not read as a free budget");
            } catch (LegacyThrottleException expected) {
                assertEquals("throttle", expected.code);
            }
        }
    }

    @Test
    public void aFailedCommitLeavesTheCounterExactlyAsPersisted() throws Exception {
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
        LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
        LegacyPinThrottle throttle = new LegacyPinThrottle(store, clock);
        throttle.seedOnce(0, 0);
        throttle.recordFailure();
        int savesBefore = store.saves;
        store.failSaves = true;

        try {
            throttle.recordFailure();
            fail("a failed commit must not be believed");
        } catch (LegacyThrottleException expected) {
            assertEquals("throttle", expected.code);
        }

        assertEquals(1, throttle.failedAttempts());
        assertEquals(1, store.state.failedAttempts);
        assertEquals(savesBefore, store.saves);
    }
}
