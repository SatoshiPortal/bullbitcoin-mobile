package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

/**
 * The prepared sequence as the plugin runs it: read the historical PIN state,
 * adopt its budget once, issue a preparation handle, compare, then read the
 * seeds from the store that preparation read.
 *
 * These tests are the reason the sequence lives in a host-testable class: they
 * prove that a damaged counter or deadline stops the call before any guess is
 * compared and before the rescue's own throttle is seeded, that a store with no
 * seed never counts as a completed preparation, that the seed read is bound to
 * the exact store the PIN was compared against, and that a session which saw
 * its store replaced stays failed closed while another session is untouched.
 */
public class LegacyRevealFlowTest {
    private static final long SECOND = 1000L;
    private static final String PIN = "1234";
    private static final String STAMP = "synthetic-store-stamp";

    private final LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
    private final LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();
    private final LegacyRevealSessions sessions = new LegacyRevealSessions();

    /** A PIN state the test can shape, read through the flow's source port. */
    private static final class PinState implements LegacyRevealFlow.PinStateSource {
        LegacyPinState state;
        RuntimeException failure;
        /** A fixed-code read failure, as the reader raises one. */
        LegacyReadException readFailure;
        int reads;
        /** Runs inside [readPinState], so a test can end the admission mid-read. */
        Runnable onRead;

        PinState(LegacyStoreFormat format, int seedCount, String storedPin,
                int attempts, long lockedUntil) {
            state = new LegacyPinState(format, seedCount, storedPin, attempts, lockedUntil, STAMP);
        }

        @Override
        public LegacyPinState readPinState() throws LegacyReadException {
            reads++;
            if (onRead != null) onRead.run();
            if (readFailure != null) throw readFailure;
            if (failure != null) throw failure;
            return state;
        }
    }

    /** The seed read, recording the stamp it was bound to. */
    private static final class Seeds implements LegacyRevealFlow.SeedSource {
        String boundStamp;
        int reads;
        LegacyKeystoreReader.SeedInventory inventory = new LegacyKeystoreReader.SeedInventory();
        LegacyReadException failure;

        Seeds() {
            inventory.seeds.put("seed_00112233", "{\"runtimeType\":\"mnemonic\"}");
        }

        @Override
        public LegacyKeystoreReader.SeedInventory readSeeds(String storeStamp)
                throws LegacyReadException {
            reads++;
            boundStamp = storeStamp;
            if (failure != null) throw failure;
            return inventory;
        }
    }

    private LegacyRevealFlow flow(LegacyRevealFlow.PinStateSource pins) {
        return new LegacyRevealFlow(pins, store, clock, sessions);
    }

    /** The plugin's lock: closing one session, never the engine. */
    private void lock(long preparation) {
        try {
            sessions.close(preparation);
        } catch (LegacyReadException e) {
            throw new AssertionError("unexpected lock failure: " + e.code, e);
        }
    }

    @Test
    public void prepareReportsTheStoreWithoutGuessing() throws Exception {
        LegacyRevealFlow.Prepared prepared = flow(new PinState(LegacyStoreFormat.ESP, 2, PIN, 0, 0))
                .prepare();

        assertEquals(LegacyStoreFormat.ESP, prepared.format);
        assertEquals(2, prepared.seedCount);
        assertTrue(prepared.pinRequired);
        assertEquals(0, prepared.remainingMillis);
        assertTrue(prepared.handle > 0);
        assertEquals(STAMP, prepared.storeStamp);
        assertEquals(1, sessions.size());
        // Adopting the budget is the only write preparation makes.
        assertEquals(1, store.saves);
    }

    @Test
    public void prepareWithoutAPinWritesNothing() throws Exception {
        LegacyRevealFlow.Prepared prepared = flow(new PinState(LegacyStoreFormat.ESP, 1, null, 0, 0))
                .prepare();

        assertEquals(1, prepared.seedCount);
        assertEquals(false, prepared.pinRequired);
        assertEquals(0, store.saves);
    }

    @Test
    public void prepareAdoptsAHistoricalBudgetOnce() throws Exception {
        flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 4, 0)).prepare();

        assertEquals(4, store.state.failedAttempts);
        assertEquals(30 * SECOND, store.state.lockedUntilMillis - clock.now);
        assertEquals(1, store.saves);

        // A second preparation over the same store must not extend the wait.
        clock.now += 10 * SECOND;
        flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 4, 0)).prepare();
        assertEquals(1, store.saves);
        assertEquals(20 * SECOND, store.state.lockedUntilMillis - clock.now);
    }

    @Test
    public void everyPreparationGetsItsOwnHandle() throws Exception {
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0));
        long first = flow.prepare().handle;
        long second = flow.prepare().handle;

        assertTrue(first > 0);
        assertTrue(second > first);
        // Two preparations of the same store coexist: the second is not a
        // replacement of the first, and Dart may still reveal through either.
        assertEquals(2, sessions.size());
        assertEquals(STAMP, sessions.admit(first).storeStamp);
        assertEquals(STAMP, sessions.admit(second).storeStamp);
    }

    @Test
    public void aSeedStoreWithoutItsStampIsNeverPrepared() throws Exception {
        // A prepared rescue is bound to the store it read. A state with seeds
        // but no stamp cannot bind anything, so preparation must refuse it
        // instead of issuing a handle a reveal cannot be bound to.
        for (String pin : new String[] {PIN, null}) {
            PinState pins = new PinState(LegacyStoreFormat.ESP, 1, pin, 0, 0);
            pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, pin, 0, 0, null);

            try {
                flow(pins).prepare();
                fail("a seed-bearing store without a stamp must not prepare");
            } catch (LegacyReadException e) {
                assertEquals("inconsistent", e.code);
            }
            // Refused before the historical budget is adopted, and no handle.
            assertEquals(0, store.saves);
            assertEquals(0, sessions.size());
        }
    }

    @Test
    public void aStoreWithoutSeedsIsNeverAPreparedRescue() throws Exception {
        for (LegacyStoreFormat format : new LegacyStoreFormat[] {
                LegacyStoreFormat.ESP, LegacyStoreFormat.EMPTY, LegacyStoreFormat.GCM}) {
            try {
                flow(new PinState(format, 0, null, 0, 0)).prepare();
                fail("a seedless " + format + " store must not prepare");
            } catch (LegacyReadException e) {
                assertEquals("inconsistent", e.code);
            }
        }
        assertEquals(0, store.saves);
        assertEquals(0, sessions.size());
    }

    @Test
    public void aDamagedCounterStopsPreparationBeforeSeeding() throws Exception {
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, -1, 0);

        try {
            flow(pins).prepare();
            fail("a negative counter is damage, not a budget");
        } catch (LegacyThrottleException e) {
            assertEquals(0, store.saves);
        }
    }

    @Test
    public void aDamagedCounterStopsTheRevealBeforeComparing() throws Exception {
        // The matcher is never reached: the counter is refused by the throttle.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;
        int savesAfterPreparation = store.saves;
        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, PIN, -1, 0, STAMP);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, "0000", seeds);
            fail("a damaged budget must not become a free guess");
        } catch (LegacyThrottleException e) {
            assertNull(seeds.boundStamp);
        }
        // Refused before the comparison: no attempt counted, nothing written.
        assertEquals(0, seeds.reads);
        assertEquals(savesAfterPreparation, store.saves);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aDamagedDeadlineStopsTheRevealBeforeComparing() throws Exception {
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;
        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, PIN, 0, -1, STAMP);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, PIN, seeds);
            fail("a damaged deadline must not become no wait at all");
        } catch (LegacyThrottleException e) {
            assertNull(seeds.boundStamp);
        }
    }

    @Test
    public void anAcceptedPinReadsTheSeedsFromTheStoreItCompared() throws Exception {
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0));
        long preparation = flow.prepare().handle;
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed = flow.reveal(preparation, PIN, seeds);

        assertEquals(LegacyPinGate.Status.AUTHORIZED, revealed.status);
        assertEquals(STAMP, seeds.boundStamp);
        assertEquals("{\"runtimeType\":\"mnemonic\"}", revealed.inventory.seeds.get("seed_00112233"));
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aWrongPinReturnsNoSeedsAndCountsTheAttempt() throws Exception {
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0));
        long preparation = flow.prepare().handle;
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed = flow.reveal(preparation, "0000", seeds);

        assertEquals(LegacyPinGate.Status.REJECTED, revealed.status);
        assertNull(revealed.inventory);
        assertNull(seeds.boundStamp);
        assertEquals(1, store.state.failedAttempts);
    }

    @Test
    public void aLockedGateReturnsTheWaitWithoutReadingASeed() throws Exception {
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 4, 0));
        long preparation = flow.prepare().handle;
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed = flow.reveal(preparation, PIN, seeds);

        assertEquals(LegacyPinGate.Status.LOCKED, revealed.status);
        assertEquals(30 * SECOND, revealed.remainingMillis);
        assertNull(seeds.boundStamp);
    }

    @Test
    public void noHistoricalPinRevealsWithoutASubmittedOne() throws Exception {
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, null, 0, 0));
        long preparation = flow.prepare().handle;
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed = flow.reveal(preparation, "", seeds);

        assertEquals(LegacyPinGate.Status.NOT_REQUIRED, revealed.status);
        assertEquals(STAMP, seeds.boundStamp);
        assertEquals(0, store.saves);
    }

    @Test
    public void aStoreReplacedAfterPreparationIsRefusedEvenWithTheSameSeedCount() throws Exception {
        // Preparation authenticated stamp A. Another store with the same seed
        // count is written before the reveal: comparing its PIN and reading its
        // seeds would authorize a store nobody prepared.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;
        int savesAfterPreparation = store.saves;

        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0, "replacement-store-stamp");
        Seeds seeds = new Seeds();
        try {
            flow.reveal(preparation, PIN, seeds);
            fail("a replaced store must not be revealed on a preparation of the old one");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }
        assertNull(seeds.boundStamp);
        assertEquals(0, seeds.reads);
        // The refusal lands before a guess is compared or a budget is adopted.
        assertEquals(savesAfterPreparation, store.saves);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aReplacementStoreWithoutAPinIsRefusedOnAPreparationThatRequiredOne() throws Exception {
        // Same seed count, no PIN: the reveal would otherwise take the
        // no-PIN path and hand out the replacement's seeds.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;

        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, null, 0, 0, "replacement-store-stamp");
        Seeds seeds = new Seeds();
        try {
            flow.reveal(preparation, "", seeds);
            fail("a replacement without a PIN must not satisfy another store's preparation");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }
        assertNull(seeds.boundStamp);
    }

    @Test
    public void aSecondRevealOnAChangedStoreIsDeniedInsteadOfFallingBack() throws Exception {
        // The first reveal found the store replaced and failed the session
        // closed. A second reveal through the same handle must not re-read the
        // replacement and authorize it: only a new preparation can bind.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;
        int savesAfterPreparation = store.saves;

        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0, "replacement-store-stamp");
        Seeds seeds = new Seeds();
        try {
            flow.reveal(preparation, PIN, seeds);
            fail("the first reveal on a replaced store must be refused");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }
        int readsAfterTheFirstReveal = pins.reads;

        Seeds again = new Seeds();
        try {
            flow.reveal(preparation, PIN, again);
            fail("a failed session must not reveal the replacement on a second attempt");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        // Refused before anything is read: no PIN state, no throttle, no seed.
        assertEquals(readsAfterTheFirstReveal, pins.reads);
        assertEquals(0, again.reads);
        assertEquals(savesAfterPreparation, store.saves);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aPreparationKeepsItsOwnStoreWhenAnotherPreparationReadsTheReplacement() throws Exception {
        // Two opens coexist. A is bound to the store it read, B to the one that
        // replaced it: revealing through A must never use B's stamp.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long a = flow.prepare().handle;

        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0, "replacement-store-stamp");
        long b = flow.prepare().handle;
        assertTrue(b > a);

        Seeds throughA = new Seeds();
        try {
            flow.reveal(a, PIN, throughA);
            fail("session A must not reveal the store B prepared");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }
        assertNull(throughA.boundStamp);

        Seeds throughB = new Seeds();
        LegacyRevealFlow.Revealed revealed = flow.reveal(b, PIN, throughB);
        assertEquals(LegacyPinGate.Status.AUTHORIZED, revealed.status);
        assertEquals("replacement-store-stamp", throughB.boundStamp);
    }

    @Test
    public void lockingOnePreparationLeavesTheOtherOpen() throws Exception {
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long a = flow.prepare().handle;
        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0, "replacement-store-stamp");
        long b = flow.prepare().handle;

        lock(a);
        Seeds throughA = new Seeds();
        try {
            flow.reveal(a, PIN, throughA);
            fail("a locked preparation must not reveal");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertEquals(0, throughA.reads);

        // Closing it again is a denial, and it revokes nothing else.
        try {
            sessions.close(a);
            fail("a stale lock must be denied");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }

        Seeds throughB = new Seeds();
        LegacyRevealFlow.Revealed revealed = flow.reveal(b, PIN, throughB);
        assertEquals(LegacyPinGate.Status.AUTHORIZED, revealed.status);
        assertEquals("replacement-store-stamp", throughB.boundStamp);
    }

    @Test
    public void anUnknownPreparationCannotReadThePinState() throws Exception {
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(99, PIN, seeds);
            fail("an unknown handle must not reach the store");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertEquals(0, pins.reads);
        assertEquals(0, seeds.reads);
        assertEquals(0, store.saves);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void revokingTheEngineClosesEveryPreparation() throws Exception {
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long a = flow.prepare().handle;
        long b = flow.prepare().handle;
        int readsBeforeDetach = pins.reads;

        sessions.revokeAll();

        for (long preparation : new long[] {a, b}) {
            Seeds seeds = new Seeds();
            try {
                flow.reveal(preparation, PIN, seeds);
                fail("a detached engine must not reveal through " + preparation);
            } catch (LegacyReadException e) {
                assertEquals("denied", e.code);
            }
            assertEquals(0, seeds.reads);
        }
        // Nothing is read after the detach, and the engine issues nothing new.
        assertEquals(readsBeforeDetach, pins.reads);
        try {
            flow.prepare();
            fail("a detached engine must not prepare");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertEquals(readsBeforeDetach, pins.reads);
        assertFalse(sessions.deliverable(a));
        assertFalse(sessions.deliverable(b));
    }

    @Test
    public void aRevealLockedWhileReadingSpendsNoGuess() throws Exception {
        // `lock` runs on the platform thread while the reader is inside the PIN
        // state read. The session that was locked must not compare a guess,
        // write a budget or decrypt a seed.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        final long preparation = flow.prepare().handle;
        int readsAfterPreparation = pins.reads;
        int savesAfterPreparation = store.saves;
        pins.onRead = () -> lock(preparation);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, PIN, seeds);
            fail("a session locked during its read must not reveal");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertEquals(readsAfterPreparation + 1, pins.reads);
        assertEquals(0, seeds.reads);
        assertEquals(savesAfterPreparation, store.saves);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aRevealLockedWhileReadingNeverFallsBackToTheReplacementStore() throws Exception {
        // The same revocation, this time while the store is also replaced. The
        // denial must win over the stamp comparison: the reveal stops before a
        // gate, a budget write or a seed read of the replacement.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        final long preparation = flow.prepare().handle;
        int savesAfterPreparation = store.saves;
        pins.onRead = () -> {
            pins.state = new LegacyPinState(
                    LegacyStoreFormat.ESP, 1, null, 0, 0, "replacement-store-stamp");
            lock(preparation);
        };
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, "", seeds);
            fail("a session locked during its read must not reveal the replacement");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertEquals(0, seeds.reads);
        assertEquals(savesAfterPreparation, store.saves);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aPreparationThatOutlivesItsAdmissionLeavesNothingBehind() throws Exception {
        // The engine detaches while the preparation is reading the store. The
        // answer is withheld, nothing is registered, and no later call can use
        // what it read.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        pins.onRead = sessions::revokeAll;
        LegacyRevealFlow flow = flow(pins);

        try {
            flow.prepare();
            fail("a preparation that outlived its admission must be denied");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertEquals(0, sessions.size());
    }

    @Test
    public void aFailedReplacementPreparationDoesNotDisturbAnEarlierOne() throws Exception {
        // Preparation A succeeded. A second preparation of a seedless
        // replacement fails, so it binds nothing; A keeps the store it read.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long a = flow.prepare().handle;

        pins.state = new LegacyPinState(
                LegacyStoreFormat.ESP, 0, PIN, 0, 0, "seedless-replacement-store");
        try {
            flow.prepare();
            fail("a seedless replacement must not prepare");
        } catch (LegacyReadException e) {
            assertEquals("inconsistent", e.code);
        }

        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0, STAMP);
        Seeds seeds = new Seeds();
        LegacyRevealFlow.Revealed revealed = flow.reveal(a, PIN, seeds);

        assertEquals(LegacyPinGate.Status.AUTHORIZED, revealed.status);
        assertEquals(STAMP, seeds.boundStamp);
    }

    @Test
    public void aPartialThrottleRecordStopsTheRevealBeforeAnyComparisonOrWrite() throws Exception {
        // The record exists in part: its counter says four failures, its
        // deadline is gone. Defaulting that deadline to zero would clear a wait
        // the old record still owed, so the reveal must refuse before comparing
        // the PIN or writing a budget. A record can only be damaged after a
        // preparation read it, so this test damages it between the two calls.
        LegacyThrottleFixture.Preferences file = new LegacyThrottleFixture.Preferences();
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealSessions sessions = new LegacyRevealSessions();
        LegacyRevealFlow flow = new LegacyRevealFlow(
                pins, new LegacyPreferencesThrottleStore(file), clock, sessions);
        long preparation = flow.prepare().handle;
        int commitsAfterPreparation = file.commits;
        file.entries.clear();
        file.entries.put(LegacyThrottlePreferences.FAILED_ATTEMPTS, 4);
        file.entries.put(LegacyThrottlePreferences.SEEDED, true);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, "0000", seeds);
            fail("a partial budget record must not be completed from defaults by a reveal");
        } catch (LegacyThrottleException e) {
            assertEquals("throttle", e.code);
        }

        assertNull(seeds.boundStamp);
        assertEquals(0, seeds.reads);
        assertEquals(commitsAfterPreparation, file.commits);
        assertEquals(4, file.attempts());
        assertFalse(file.entries.containsKey(LegacyThrottlePreferences.LOCKED_UNTIL));
    }

    @Test
    public void aPartialThrottleRecordStopsThePreparationBeforeAdoptingABudget() throws Exception {
        LegacyThrottleFixture.Preferences file = partialRecord();
        LegacyRevealFlow flow = new LegacyRevealFlow(
                new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0),
                new LegacyPreferencesThrottleStore(file), clock, sessions);

        try {
            flow.prepare();
            fail("a partial budget record must not be completed from defaults by a preparation");
        } catch (LegacyThrottleException e) {
            assertEquals("throttle", e.code);
        }

        assertEquals(0, file.commits);
        assertFalse(file.entries.containsKey(LegacyThrottlePreferences.LOCKED_UNTIL));
    }

    @Test
    public void aThrottleRecordThatNeverAdoptedTheBudgetStopsThePreparation() throws Exception {
        // A complete record whose `seeded` is false was never written by this
        // rescue, and treating it as fresh would clear a running cooldown.
        LegacyThrottleFixture.Preferences file = new LegacyThrottleFixture.Preferences()
                .with(4, clock.now + 30 * SECOND, false);
        LegacyRevealFlow flow = new LegacyRevealFlow(
                new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0),
                new LegacyPreferencesThrottleStore(file), clock, sessions);

        try {
            flow.prepare();
            fail("a record that never adopted the budget must not prepare");
        } catch (LegacyThrottleException e) {
            assertEquals("throttle", e.code);
        }

        // Nothing compared, nothing written, and the wait it still owes kept.
        assertEquals(0, file.commits);
        assertEquals(4, file.attempts());
        assertEquals(clock.now + 30 * SECOND, file.until());
        assertEquals(0, sessions.size());
    }

    @Test
    public void aThrottleRecordThatNeverAdoptedTheBudgetStopsTheReveal() throws Exception {
        LegacyThrottleFixture.Preferences file = new LegacyThrottleFixture.Preferences();
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealSessions sessions = new LegacyRevealSessions();
        LegacyRevealFlow flow = new LegacyRevealFlow(
                pins, new LegacyPreferencesThrottleStore(file), clock, sessions);
        long preparation = flow.prepare().handle;
        int commitsAfterPreparation = file.commits;
        // The record is replaced, between the preparation and the reveal, by one
        // that was never adopted and still holds a wait.
        file.entries.clear();
        file.entries.put(LegacyThrottlePreferences.FAILED_ATTEMPTS, 4);
        file.entries.put(LegacyThrottlePreferences.LOCKED_UNTIL, clock.now + 30 * SECOND);
        file.entries.put(LegacyThrottlePreferences.SEEDED, false);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, PIN, seeds);
            fail("a record that never adopted the budget must not reveal");
        } catch (LegacyThrottleException e) {
            assertEquals("throttle", e.code);
        }

        assertEquals(0, seeds.reads);
        assertEquals(commitsAfterPreparation, file.commits);
        assertEquals(4, file.attempts());
    }

    /** A previously seeded record whose deadline field was lost. */
    private static LegacyThrottleFixture.Preferences partialRecord() {
        LegacyThrottleFixture.Preferences file = new LegacyThrottleFixture.Preferences();
        file.entries.put(LegacyThrottlePreferences.FAILED_ATTEMPTS, 4);
        file.entries.put(LegacyThrottlePreferences.SEEDED, true);
        return file;
    }

    @Test
    public void aStoreReplacedBetweenComparisonAndReadIsRefused() throws Exception {
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, null, 0, 0));
        long preparation = flow.prepare().handle;
        Seeds seeds = new Seeds();
        seeds.failure = new LegacyReadException("changed");

        try {
            flow.reveal(preparation, "", seeds);
            fail("a replaced store must not serve its seeds");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }
    }

    @Test
    public void aRevealOnAStoreThatLostItsSeedsSpendsNoGuess() throws Exception {
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;
        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 0, PIN, 0, 0, STAMP);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, "0000", seeds);
            fail("a seedless store must not be revealed");
        } catch (LegacyReadException e) {
            assertEquals("inconsistent", e.code);
        }
        assertNull(seeds.boundStamp);
        // No seed, no budget: nothing written and no guess spent.
        assertEquals(0, seeds.reads);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aSuccessfulAnswerStopsBeingDeliverableOnceItsSessionFails() throws Exception {
        // The reader completes a reveal, its answer is queued for the platform
        // thread, and a second reveal finds the store replaced before that
        // answer is delivered. The first answer carries seeds, so it must be
        // withheld once the session is FAILED.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed = flow.reveal(preparation, PIN, seeds);
        assertEquals(LegacyPinGate.Status.AUTHORIZED, revealed.status);
        // Still deliverable at the instant the answer was produced...
        assertTrue(sessions.deliverable(preparation));

        pins.state = new LegacyPinState(
                LegacyStoreFormat.ESP, 1, PIN, 0, 0, "replacement-store-stamp");
        try {
            flow.reveal(preparation, PIN, new Seeds());
            fail("the replaced store must refuse the second reveal");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }

        // ...and not deliverable any more once the session failed closed.
        assertFalse("a failed session must not deliver an earlier success",
                sessions.deliverable(preparation));
    }

    @Test
    public void aChangedReadFailureAtThePinStateFailsTheHandle() throws Exception {
        // A `changed` read failure means the store this preparation bound is
        // gone. It must fail the handle permanently: a later reveal through it
        // must not fall back to whatever store is there now.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;
        pins.readFailure = new LegacyReadException("changed");

        try {
            flow.reveal(preparation, PIN, new Seeds());
            fail("a changed read must be propagated");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }
        pins.readFailure = null;
        int readsAfterTheFailure = pins.reads;
        Seeds again = new Seeds();

        try {
            flow.reveal(preparation, PIN, again);
            fail("a changed read failure must fail the handle, not leave it open");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        // Refused before another read, another guess or a seed.
        assertEquals(readsAfterTheFailure, pins.reads);
        assertEquals(0, again.reads);
    }

    @Test
    public void aChangedReadFailureAtTheSeedsFailsTheHandle() throws Exception {
        // The same failure at the last read: the seeds belong to a store that
        // changed, and the handle must not be usable afterwards either.
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, null, 0, 0));
        long preparation = flow.prepare().handle;
        Seeds seeds = new Seeds();
        seeds.failure = new LegacyReadException("changed");

        try {
            flow.reveal(preparation, "", seeds);
            fail("a changed seed read must be propagated");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }

        Seeds again = new Seeds();
        try {
            flow.reveal(preparation, "", again);
            fail("a changed seed read must fail the handle, not leave it open");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertEquals(0, again.reads);
    }

    @Test
    public void aTransientReadFailureLeavesTheHandleOpen() throws Exception {
        // A locked or unavailable store is not a replaced one: failing the
        // handle there would turn a retryable condition into a dead session.
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);
        LegacyRevealFlow flow = flow(pins);
        long preparation = flow.prepare().handle;
        pins.readFailure = new LegacyReadException("locked");

        try {
            flow.reveal(preparation, PIN, new Seeds());
            fail("the failure must be propagated");
        } catch (LegacyReadException e) {
            assertEquals("locked", e.code);
        }
        pins.readFailure = null;

        Seeds seeds = new Seeds();
        LegacyRevealFlow.Revealed revealed = flow.reveal(preparation, PIN, seeds);

        assertEquals(LegacyPinGate.Status.AUTHORIZED, revealed.status);
        assertEquals(STAMP, seeds.boundStamp);
    }

    @Test
    public void aRevealLockedDuringTheThrottleLoadNeverCompares() throws Exception {
        // `lock` lands while the throttle's own record is being loaded, before
        // the adoption or the comparison. Neither may happen afterwards, and
        // no seed may be read.
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0));
        long preparation = flow.prepare().handle;
        int savesAfterPreparation = store.saves;
        store.onLoad = () -> lock(preparation);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, PIN, seeds);
            fail("a session locked during the throttle load must not reveal");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }

        assertEquals(savesAfterPreparation, store.saves);
        assertEquals(0, store.state.failedAttempts);
        assertEquals(0, seeds.reads);
        store.onLoad = null;
    }

    @Test
    public void aRevealWhoseThrottleRecordWasLostAdoptsNothingWhenLockedDuringTheLoad() throws Exception {
        // The rescue's own record is gone between the preparation and the
        // reveal (cleared data, or a damaged record rewritten): the reveal's
        // gate loads an unseeded record and would adopt the historical budget
        // again. A lock that lands during that load must stop the adoption: it
        // is a persistent write made for a request that can deliver nothing.
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0));
        long preparation = flow.prepare().handle;
        int savesAfterPreparation = store.saves;
        store.state = new LegacyPinThrottle.State(0, 0, false);
        store.onLoad = () -> lock(preparation);
        Seeds seeds = new Seeds();

        try {
            flow.reveal(preparation, PIN, seeds);
            fail("a session locked during the throttle load must not adopt a budget");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }

        assertEquals(savesAfterPreparation, store.saves);
        assertFalse(store.state.seeded);
        assertEquals(0, store.state.failedAttempts);
        assertEquals(0, seeds.reads);
        store.onLoad = null;
    }

    @Test
    public void aPreparationRevokedDuringTheThrottleLoadNeverAdopts() throws Exception {
        // The engine detaches while the throttle record is loaded. Adopting the
        // historical budget afterwards would be a write for a request that can
        // deliver nothing.
        LegacyRevealFlow flow = flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 4, 0));
        store.onLoad = sessions::revokeAll;

        try {
            flow.prepare();
            fail("a preparation revoked during the throttle load must be denied");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }

        assertEquals(0, store.saves);
        assertEquals(0, sessions.size());
        store.onLoad = null;
    }

    @Test
    public void aPreparationBeyondTheBoundedSessionsIsRefusedBeforeReading() throws Exception {
        // At the bound, a preparation is refused before the store is read, so a
        // codec that never delivers an answer cannot keep the registry growing.
        long first = sessions.open("store-0");
        for (int i = 1; i < LegacyRevealSessions.MAX_SESSIONS; i++) {
            sessions.open("store-" + i);
        }
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0);

        try {
            flow(pins).prepare();
            fail("a registry at its bound must refuse a new preparation");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }

        assertEquals(0, pins.reads);
        assertEquals(LegacyRevealSessions.MAX_SESSIONS, sessions.size());
        // The handles that already exist keep working.
        assertEquals("store-0", sessions.admit(first).storeStamp);
    }
}
