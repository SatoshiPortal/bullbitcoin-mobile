package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.Test;

/**
 * The historical gate: three free comparisons, then a counted cooldown, and a
 * locked gate that never looks at the guess.
 */
public class LegacyPinGateTest {
    private static final long SECOND = 1000L;
    private static final String PIN = "1234";
    private static final String STAMP = "synthetic-store-stamp";

    private final LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
    private final LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();

    private LegacyPinGate gate() throws Exception {
        return new LegacyPinGate(new LegacyPinThrottle(store, clock));
    }

    private static LegacyAuthorizeTicket ticket(LegacyRescueAuthorization authorization) {
        return new LegacyAuthorizeTicket(authorization);
    }

    @Test
    public void aCorrectPinIsAcceptedAndIssuesTheGrant() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        gate.seed(0, 0);

        LegacyPinGate.Outcome outcome = gate.authorize(PIN, PIN, ticket(authorization), STAMP);

        assertEquals(LegacyPinGate.Status.AUTHORIZED, outcome.status);
        assertNotNull(outcome.grant);
        assertTrue(authorization.accept(outcome.grant));
        assertEquals(0, gate.failedAttempts());
    }

    @Test
    public void aCorrectPinAfterFailuresResetsTheCounter() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        gate.authorize(PIN, "0000", ticket(authorization), STAMP);
        gate.authorize(PIN, "1111", ticket(authorization), STAMP);
        assertEquals(2, gate.failedAttempts());

        assertEquals(LegacyPinGate.Status.AUTHORIZED, gate.authorize(PIN, PIN, ticket(authorization), STAMP).status);

        assertEquals(0, gate.failedAttempts());
        assertEquals(0, gate.remainingMillis());
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aWrongPinIsRejectedWithoutAGrantAndIsPersisted() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        gate.seed(0, 0);

        LegacyPinGate.Outcome outcome = gate.authorize(PIN, "0000", ticket(authorization), STAMP);

        assertEquals(LegacyPinGate.Status.REJECTED, outcome.status);
        assertNull(outcome.grant);
        assertFalse(authorization.isGranted());
        assertEquals(1, gate.failedAttempts());
        assertEquals(1, store.state.failedAttempts);
    }

    @Test
    public void theFirstThreeFailuresAreFreeAndTheFourthStartsThirtySeconds() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        gate.seed(0, 0);

        for (int attempt = 1; attempt <= 3; attempt++) {
            assertEquals(LegacyPinGate.Status.REJECTED, gate.authorize(PIN, "0000", ticket(authorization), STAMP).status);
            assertEquals(0, gate.remainingMillis());
        }

        LegacyPinGate.Outcome fourth = gate.authorize(PIN, "0000", ticket(authorization), STAMP);

        assertEquals(LegacyPinGate.Status.LOCKED, fourth.status);
        assertNull(fourth.grant);
        assertEquals(30 * SECOND, fourth.remainingMillis);
        assertEquals(30 * SECOND, gate.remainingMillis());
    }

    @Test
    public void aLockedGateNeverComparesTheGuess() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        // The matcher is the thing that must not run: a cooldown must not be
        // probeable, not merely answered the same way.
        LegacyPinGate gate = new LegacyPinGate(
                new LegacyPinThrottle(store, clock),
                (stored, candidate) -> {
                    throw new AssertionError("a locked gate compared a guess");
                });
        // Five historical failures left the old app locked out.
        gate.seed(5, 0);
        assertTrue(gate.remainingMillis() > 0);

        LegacyPinGate.Outcome locked = gate.authorize(PIN, PIN, ticket(authorization), STAMP);

        assertEquals(LegacyPinGate.Status.LOCKED, locked.status);
        assertFalse(authorization.isGranted());
        // Five historical failures are two paid ones: sixty seconds.
        assertEquals(60 * SECOND, locked.remainingMillis);
        // A refused attempt does not extend the wait, and still does not compare.
        assertEquals(60 * SECOND, gate.authorize(PIN, PIN, ticket(authorization), STAMP).remainingMillis);
    }

    @Test
    public void theCooldownEndsWithTimeAndThenThePinCanBeAccepted() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        for (int attempt = 1; attempt <= 4; attempt++) gate.authorize(PIN, "0000", ticket(authorization), STAMP);
        assertEquals(30 * SECOND, gate.remainingMillis());

        clock.now += 30 * SECOND;

        assertEquals(LegacyPinGate.Status.AUTHORIZED, gate.authorize(PIN, PIN, ticket(authorization), STAMP).status);
        assertTrue(authorization.isGranted());
    }

    @Test
    public void aHistoricalCounterBeyondTheFreeAttemptsLocksFromTheStart() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();

        // Six failures on the old build are three free and three paid.
        gate.seed(6, 0);

        assertEquals(90 * SECOND, gate.remainingMillis());
        assertEquals(LegacyPinGate.Status.LOCKED, gate.authorize(PIN, PIN, ticket(authorization), STAMP).status);
        assertFalse(authorization.isGranted());
    }

    @Test
    public void aPersistedDeadlineSurvivesARestart() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        for (int attempt = 1; attempt <= 4; attempt++) gate.authorize(PIN, "0000", ticket(authorization), STAMP);

        // A second engine or a new process builds a fresh gate over the same store.
        LegacyRescueAuthorization second = new LegacyRescueAuthorization();
        LegacyPinGate restarted = gate();
        restarted.seed(0, 0);

        assertEquals(4, restarted.failedAttempts());
        assertEquals(30 * SECOND, restarted.remainingMillis());
        assertEquals(LegacyPinGate.Status.LOCKED,
                restarted.authorize(PIN, PIN, ticket(second), STAMP).status);
    }

    @Test
    public void aMissingHistoricalPinNeedsNoComparison() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = new LegacyPinGate(
                new LegacyPinThrottle(store, clock), (stored, candidate) -> {
                    throw new AssertionError("there was no stored PIN to compare");
                });

        LegacyPinGate.Outcome outcome = gate.authorize(null, "", ticket(authorization), STAMP);

        assertEquals(LegacyPinGate.Status.NOT_REQUIRED, outcome.status);
        assertTrue(authorization.accept(outcome.grant));
    }

    @Test
    public void anUncountableAttemptFailsClosedWithoutAGrant() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        gate.seed(0, 0);
        store.failSaves = true;

        LegacyPinGate.Outcome outcome = gate.authorize(PIN, PIN, ticket(authorization), STAMP);

        assertEquals(LegacyPinGate.Status.FAILED, outcome.status);
        assertNull(outcome.grant);
        assertFalse(authorization.isGranted());
    }

    @Test
    public void aRevokeDuringTheComparisonLeavesNoGrant() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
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
        // The request was submitted before the lock, and the lock lands while
        // the comparison is still running.
        LegacyAuthorizeTicket ticket = ticket(authorization);
        AtomicReference<LegacyPinGate.Outcome> outcome = new AtomicReference<>();
        AtomicReference<Throwable> failure = new AtomicReference<>();
        Thread worker = new Thread(() -> {
            try {
                outcome.set(gate.authorize(PIN, PIN, ticket, STAMP));
            } catch (Throwable e) {
                failure.set(e);
            }
        });
        worker.start();
        assertTrue(entered.await(10, TimeUnit.SECONDS));
        authorization.revoke();
        release.countDown();
        worker.join(10_000);

        assertEquals(null, failure.get());
        // Denied, not a throttle failure and not an accepted login.
        assertEquals(LegacyPinGate.Status.REVOKED, outcome.get().status);
        assertNull(outcome.get().grant);
        assertFalse(authorization.isGranted());
        // The matched comparison still reset the budget the policy lets it reset.
        assertEquals(0, gate.failedAttempts());
    }

    @Test
    public void aFreshTicketAfterTheLockAuthorizesAgain() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        gate.seed(3, 0);
        LegacyAuthorizeTicket stale = ticket(authorization);
        authorization.revoke();
        assertNull(stale.mint(STAMP));

        LegacyPinGate.Outcome outcome = gate.authorize(PIN, PIN, ticket(authorization), STAMP);

        assertEquals(LegacyPinGate.Status.AUTHORIZED, outcome.status);
        assertNotNull(outcome.grant);
        assertTrue(authorization.accept(outcome.grant));
    }

    @Test
    public void aMissingPinWithARevokedTicketIssuesNoGrant() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyPinGate gate = gate();
        LegacyAuthorizeTicket ticket = ticket(authorization);
        authorization.revoke();

        LegacyPinGate.Outcome outcome = gate.authorize(null, "", ticket, STAMP);

        assertEquals(LegacyPinGate.Status.REVOKED, outcome.status);
        assertNull(outcome.grant);
        assertFalse(authorization.isGranted());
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
