package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;

/**
 * The prepared sequence as the plugin runs it: read the historical PIN state,
 * adopt its budget once, then compare.
 *
 * These tests are the reason the sequence lives in a host-testable class: they
 * prove that a damaged counter or deadline stops the call before any guess is
 * compared and before the rescue's own throttle is written, and that a request
 * which outlived a lock never reads the historical PIN or adopts a budget the
 * engine has already revoked.
 */
public class LegacyPinSessionTest {
    private static final String PIN = LegacyKeystoreReader.PIN_KEY;
    private static final String SEED = "seed_00112233";
    private static final String SEED_BYTES = "{\"runtimeType\":\"bytes\",\"bytes\":[1]}";
    private static final long SECOND = 1000L;
    private static final long NOW = 1_000_000L;
    private static final long WAIT = 5L;
    private static final long HELD = 300L;

    private LegacyStoreFixture fixture;
    private LegacyThrottleFixture.MemoryStore store;
    private LegacyThrottleFixture.Clock clock;
    private LegacyRescueAuthorization authorization;

    @Before
    public void setup() throws Exception {
        fixture = new LegacyStoreFixture();
        store = new LegacyThrottleFixture.MemoryStore();
        clock = new LegacyThrottleFixture.Clock(NOW);
        authorization = new LegacyRescueAuthorization();
    }

    @After
    public void cleanup() throws Exception {
        fixture.delete();
    }

    private LegacyPinSession session() {
        return new LegacyPinSession(fixture.reader(), store, clock);
    }

    private LegacyRescueTicket ticket() {
        return new LegacyRescueTicket(authorization);
    }

    @Test
    public void aSoundStoreSeedsOnceThenAcceptsTheCorrectPin() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "3",
                SEED, SEED_BYTES));

        LegacyPinSession.Prepared prepared = session().prepare(ticket());
        assertTrue(prepared.pinRequired);
        assertEquals(1, prepared.seedCount);
        assertEquals(0, prepared.remainingMillis);
        // The historical counter was adopted, once, and committed.
        assertEquals(3, store.state.failedAttempts);
        assertTrue(store.state.seeded);
        assertEquals(1, store.saves);

        LegacyPinGate.Outcome outcome = session().authorize("1234", ticket());
        assertEquals(LegacyPinGate.Status.AUTHORIZED, outcome.status);
        // The success reset is the only thing that clears the budget.
        assertEquals(0, store.state.failedAttempts);
        assertEquals(0, store.state.lockedUntilMillis);
        assertTrue(authorization.accept(outcome.grant));
        // The grant names the exact store the PIN state was read from, so a
        // later read can prove it opens the same bytes.
        assertEquals(fixture.reader().readPinState().stamp,
                authorization.stampOf(outcome.grant));
    }

    @Test
    public void aSeedlessHistoricalStoreCannotPrepare() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234"));

        try {
            session().prepare(ticket());
            fail("a legacy store with no seed must never prepare a rescue");
        } catch (LegacyReadException e) {
            assertEquals("inconsistent", e.code);
        }
        // Nothing was adopted for a store that holds nothing to rescue.
        assertEquals(0, store.saves);
    }

    @Test
    public void aStoreReplacedByAZeroSeedCbcStoreCannotAuthorize() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", SEED, SEED_BYTES));
        assertEquals(1, session().prepare(ticket()).seedCount);
        int saves = store.saves;
        assertEquals(1, saves);

        // The store that prepared is replaced, before any guess, by one that
        // holds the same PIN and no seed at all.
        fixture.writeCbc(Map.of(PIN, "1234"));

        assertAuthorizeRefused(() -> session().authorize("1234", ticket()));
        // No budget was adopted, written or reset, and no grant was minted.
        assertEquals(saves, store.saves);
        assertEquals(0, store.state.failedAttempts);
        assertFalse(authorization.isGranted());
    }

    @Test
    public void aStoreReplacedByAZeroSeedEspStoreCannotAuthorize() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", SEED, SEED_BYTES));
        assertEquals(1, session().prepare(ticket()).seedCount);
        int saves = store.saves;

        // Same replacement, under the other historical cipher: the count check
        // is about the inventory, not the file layout.
        fixture.writeEsp(Map.of(PIN, "1234"), false);

        assertAuthorizeRefused(() -> session().authorize("1234", ticket()));
        assertEquals(saves, store.saves);
        assertEquals(0, store.state.failedAttempts);
        assertFalse(authorization.isGranted());
    }

    private void assertAuthorizeRefused(Checked action) throws Exception {
        try {
            action.run();
            fail("a store that now holds no seed must not authorize, compare or mint");
        } catch (LegacyReadException e) {
            assertEquals("inconsistent", e.code);
        }
    }

    @Test
    public void aWrongGuessIsChargedAgainstTheAdoptedBudget() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "2",
                SEED, SEED_BYTES));

        // The third historical failure is still free.
        LegacyPinGate.Outcome rejected = session().authorize("9999", ticket());
        assertEquals(LegacyPinGate.Status.REJECTED, rejected.status);
        assertEquals(null, rejected.grant);
        assertEquals(3, store.state.failedAttempts);

        // The fourth starts the thirty-second wait.
        LegacyPinGate.Outcome firstLock = session().authorize("9999", ticket());
        assertEquals(LegacyPinGate.Status.LOCKED, firstLock.status);
        assertEquals(30 * SECOND, firstLock.remainingMillis);
        assertEquals(null, firstLock.grant);
        assertEquals(4, store.state.failedAttempts);

        // A running wait is not probed: the correct PIN is locked out too,
        // with no comparison and no extra charge.
        int saves = store.saves;
        LegacyPinGate.Outcome locked = session().authorize("1234", ticket());
        assertEquals(LegacyPinGate.Status.LOCKED, locked.status);
        assertEquals(null, locked.grant);
        assertEquals(4, store.state.failedAttempts);
        assertEquals(saves, store.saves);
        assertFalse(authorization.accept(locked.grant));
    }

    @Test
    public void aDamagedCounterCannotAuthorizeEvenWithTheCorrectPin() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "x"));
        // The rescue had already counted seven failures before the damage.
        store.state = new LegacyPinThrottle.State(7, NOW + 60 * SECOND, true);

        assertUnreadable(() -> session().prepare(ticket()));
        assertUnreadable(() -> session().authorize("1234", ticket()));
        assertThrottleUntouched(7, NOW + 60 * SECOND);

        // A negative counter is damage too, not a fresh budget.
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "-4"));
        assertUnreadable(() -> session().authorize("1234", ticket()));
        assertThrottleUntouched(7, NOW + 60 * SECOND);
    }

    @Test
    public void aDamagedDeadlineCannotAuthorizeOrClearTheWait() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "6",
                LegacyKeystoreReader.LOCKED_UNTIL_KEY, "tomorrow"));
        store.state = new LegacyPinThrottle.State(6, NOW + 90 * SECOND, true);

        assertUnreadable(() -> session().authorize("1234", ticket()));
        assertThrottleUntouched(6, NOW + 90 * SECOND);

        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "6",
                LegacyKeystoreReader.LOCKED_UNTIL_KEY, "-1"));
        assertUnreadable(() -> session().authorize("1234", ticket()));
        assertThrottleUntouched(6, NOW + 90 * SECOND);
    }

    @Test
    public void aRequestSubmittedBeforeALockIssuesNoGrantAndNeverThrows() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", SEED, SEED_BYTES));
        LegacyPinSession session = session();
        session.prepare(ticket());
        // The request is submitted, then the lock lands before it completes.
        LegacyRescueTicket stale = ticket();
        authorization.revoke();

        LegacyPinGate.Outcome denied = session.authorize("1234", stale);

        // Denied, not a throttle failure: the lock is a lifecycle decision.
        assertEquals(LegacyPinGate.Status.REVOKED, denied.status);
        assertEquals(null, denied.grant);
        assertFalse(authorization.isGranted());

        // The next request, submitted after the lock, authorizes normally.
        LegacyPinGate.Outcome fresh = session.authorize("1234", ticket());
        assertEquals(LegacyPinGate.Status.AUTHORIZED, fresh.status);
        assertTrue(authorization.accept(fresh.grant));
    }

    @Test
    public void aStoreWithoutAPinAuthorizesWithoutTouchingTheThrottle() throws Exception {
        fixture.writeCbc(Map.of(SEED, SEED_BYTES));

        LegacyPinSession.Prepared prepared = session().prepare(ticket());
        assertFalse(prepared.pinRequired);
        assertEquals(1, prepared.seedCount);
        assertEquals(0, store.saves);

        LegacyPinGate.Outcome outcome = session().authorize("", ticket());
        assertEquals(LegacyPinGate.Status.NOT_REQUIRED, outcome.status);
        assertTrue(authorization.accept(outcome.grant));
        assertEquals(0, store.saves);
    }

    @Test
    public void aQueuedPreparationThatOutlivedALockReadsNothingAndWritesNothing() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "3",
                SEED, SEED_BYTES));
        ForbiddenReads reads = new ForbiddenReads();
        LegacyPinSession session = new LegacyPinSession(reads, store, clock);
        // The request is submitted — its ticket is taken here — and the app
        // then goes inactive before the reader's queue takes the task.
        LegacyRescueTicket stale = ticket();
        authorization.revoke();

        assertDenied(() -> session.prepare(stale));

        // The task never looked at the historical PIN, never adopted a budget
        // and never wrote one: the work of a revoked request is not done at all.
        assertEquals(0, reads.reads.get());
        assertEquals(0, store.saves);
        assertFalse(store.state.seeded);
    }

    @Test
    public void aPreparationSuspendedInItsReadAdoptsNothingAfterALock() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "3",
                SEED, SEED_BYTES));
        SuspendedReads reads = new SuspendedReads();
        LegacyPinSession session = new LegacyPinSession(reads, store, clock);
        LegacyRescueTicket ticket = ticket();
        ExecutorService pool = Executors.newSingleThreadExecutor();
        try {
            Future<LegacyPinSession.Prepared> preparing = pool.submit(() -> session.prepare(ticket));
            assertTrue(reads.entered.await(WAIT, TimeUnit.SECONDS));

            // The app goes inactive while the PIN state is being read.
            authorization.revoke();
            reads.release.countDown();

            // The stale preparation is denied rather than delivered, with no
            // historical counter adopted behind the lock.
            assertDenied(preparing);
        } finally {
            pool.shutdownNow();
        }
        assertEquals(1, reads.reads.get());
        assertEquals(0, store.saves);
        assertFalse(store.state.seeded);
        assertFalse(authorization.isGranted());

        // Only the lock refused that attempt: a fresh one prepares normally.
        LegacyPinSession.Prepared fresh = session.prepare(ticket());
        assertTrue(fresh.pinRequired);
        assertEquals(3, store.state.failedAttempts);
        assertEquals(1, store.saves);
    }

    @Test
    public void aLockThatLandsBetweenTheReadAndTheSeedLeavesTheBudgetUnwritten() throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "3",
                SEED, SEED_BYTES));
        // Preparing the gate loads the persisted budget after the historical
        // state was read and immediately before the counter is adopted: a lock
        // landing in that window must stop the preparation, never be written
        // past by the adoption it revoked.
        store.onLoad = authorization::revoke;

        assertDenied(() -> session().prepare(ticket()));

        assertEquals(0, store.saves);
        assertFalse(store.state.seeded);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aLockSubmittedDuringTheSeedWaitsForItAndOneConsistentWriteStands()
            throws Exception {
        fixture.writeCbc(Map.of(PIN, "1234", LegacyKeystoreReader.ATTEMPTS_KEY, "3",
                SEED, SEED_BYTES));
        GatedStore gated = new GatedStore();
        LegacyPinSession session = new LegacyPinSession(fixture.reader(), gated, clock);
        LegacyRescueTicket ticket = ticket();
        ExecutorService pool = Executors.newFixedThreadPool(2);
        try {
            Future<LegacyPinSession.Prepared> preparing = pool.submit(() -> session.prepare(ticket));
            assertTrue(gated.committing.await(WAIT, TimeUnit.SECONDS));

            // The lock cannot land in the middle of the adoption: it waits for
            // the write it would otherwise interleave with.
            Future<?> locking = pool.submit(authorization::revoke);
            assertFalse("a lock must not complete while the budget is being adopted",
                    finished(locking, HELD));
            gated.release.countDown();

            LegacyPinSession.Prepared prepared = preparing.get(WAIT, TimeUnit.SECONDS);
            locking.get(WAIT, TimeUnit.SECONDS);

            // Seed first, lock after: the adoption is one complete, consistent
            // write and the grant is gone once the lock has returned.
            assertTrue(prepared.pinRequired);
            assertEquals(1, gated.saves);
            assertEquals(3, gated.state.failedAttempts);
            assertTrue(gated.state.seeded);
            assertFalse(authorization.isGranted());

            // And a prepared budget is adopted once, not again after the lock.
            LegacyPinSession.Prepared again = session.prepare(ticket());
            assertEquals(1, again.seedCount);
            assertEquals(1, gated.saves);
        } finally {
            gated.release.countDown();
            pool.shutdownNow();
        }
    }

    /**
     * A PIN read a stale request must never reach: it fails the test by name
     * instead of quietly returning inventory the rescue should not have seen.
     */
    private final class ForbiddenReads implements LegacyPinSession.PinStateSource {
        final AtomicInteger reads = new AtomicInteger();

        @Override
        public LegacyPinState readPinState() {
            reads.incrementAndGet();
            throw new AssertionError("a revoked preparation must not read the historical PIN");
        }
    }

    /**
     * The slow PIN read, behind a gate: nothing is read until the test releases
     * it, exactly as a task waiting in the reader's queue reads nothing.
     */
    private final class SuspendedReads implements LegacyPinSession.PinStateSource {
        final CountDownLatch entered = new CountDownLatch(1);
        final CountDownLatch release = new CountDownLatch(1);
        final AtomicInteger reads = new AtomicInteger();

        @Override
        public LegacyPinState readPinState() throws LegacyReadException {
            reads.incrementAndGet();
            entered.countDown();
            try {
                if (!release.await(WAIT, TimeUnit.SECONDS)) {
                    throw new LegacyReadException("unreadable");
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw new LegacyReadException("unreadable");
            }
            return fixture.reader().readPinState();
        }
    }

    /** A durable budget whose first commit the test can hold open. */
    private static final class GatedStore implements LegacyPinThrottle.Store {
        final CountDownLatch committing = new CountDownLatch(1);
        final CountDownLatch release = new CountDownLatch(1);
        LegacyPinThrottle.State state = new LegacyPinThrottle.State(0, 0, false);
        int saves;

        @Override
        public LegacyPinThrottle.State load() {
            return state;
        }

        @Override
        public void save(LegacyPinThrottle.State next) throws LegacyThrottleException {
            committing.countDown();
            try {
                if (!release.await(WAIT, TimeUnit.SECONDS)) {
                    throw new LegacyThrottleException("throttle");
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                throw new LegacyThrottleException("throttle");
            }
            saves++;
            state = next;
        }
    }

    private static boolean finished(Future<?> future, long millis) throws Exception {
        try {
            future.get(millis, TimeUnit.MILLISECONDS);
            return true;
        } catch (TimeoutException e) {
            return false;
        }
    }

    private static void assertDenied(Checked action) throws Exception {
        try {
            action.run();
            fail("a request that outlived its admission must not prepare a rescue");
        } catch (LegacyRescueDeniedException expected) {
            // Denied, not a read or throttle failure: a lock is a lifecycle
            // decision, not a store the rescue could not open.
        }
    }

    private static void assertDenied(Future<?> preparing) throws Exception {
        try {
            preparing.get(WAIT, TimeUnit.SECONDS);
            fail("a preparation suspended through a lock must not deliver its result");
        } catch (ExecutionException e) {
            if (!(e.getCause() instanceof LegacyRescueDeniedException)) {
                throw e;
            }
        }
    }

    private void assertThrottleUntouched(int attempts, long lockedUntil) {
        assertEquals(attempts, store.state.failedAttempts);
        assertEquals(lockedUntil, store.state.lockedUntilMillis);
        // No seed, no failure charge and no reset: nothing was written.
        assertEquals(0, store.saves);
    }

    private static void assertUnreadable(Checked action) throws Exception {
        try {
            action.run();
            fail("a damaged historical counter or deadline must not be read as zero");
        } catch (LegacyReadException e) {
            assertEquals("unreadable", e.code);
        }
    }

    private interface Checked {
        void run() throws Exception;
    }
}
