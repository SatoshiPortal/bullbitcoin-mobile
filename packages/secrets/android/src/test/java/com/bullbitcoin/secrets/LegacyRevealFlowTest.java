package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

/**
 * The prepared sequence as the plugin runs it: read the historical PIN state,
 * adopt its budget once, compare, then read the seeds from the store the
 * comparison was made on.
 *
 * These tests are the reason the sequence lives in a host-testable class: they
 * prove that a damaged counter or deadline stops the call before any guess is
 * compared and before the rescue's own throttle is seeded, that a store with no
 * seed never counts as a completed preparation, and that the seed read is bound
 * to the exact store the PIN was compared against.
 */
public class LegacyRevealFlowTest {
    private static final long SECOND = 1000L;
    private static final String PIN = "1234";
    private static final String STAMP = "synthetic-store-stamp";

    private final LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000);
    private final LegacyThrottleFixture.MemoryStore store = new LegacyThrottleFixture.MemoryStore();

    /** A PIN state the test can shape, read through the flow's source port. */
    private static final class PinState implements LegacyRevealFlow.PinStateSource {
        LegacyPinState state;
        RuntimeException failure;

        PinState(LegacyStoreFormat format, int seedCount, String storedPin,
                int attempts, long lockedUntil) {
            state = new LegacyPinState(format, seedCount, storedPin, attempts, lockedUntil, STAMP);
        }

        @Override
        public LegacyPinState readPinState() {
            if (failure != null) throw failure;
            return state;
        }
    }

    /** The seed read, recording the stamp it was bound to. */
    private static final class Seeds implements LegacyRevealFlow.SeedSource {
        String boundStamp;
        LegacyKeystoreReader.SeedInventory inventory = new LegacyKeystoreReader.SeedInventory();
        LegacyReadException failure;

        Seeds() {
            inventory.seeds.put("seed_00112233", "{\"runtimeType\":\"mnemonic\"}");
        }

        @Override
        public LegacyKeystoreReader.SeedInventory readSeeds(String storeStamp)
                throws LegacyReadException {
            boundStamp = storeStamp;
            if (failure != null) throw failure;
            return inventory;
        }
    }

    private LegacyRevealFlow flow(LegacyRevealFlow.PinStateSource pins) {
        return new LegacyRevealFlow(pins, store, clock);
    }

    @Test
    public void prepareReportsTheStoreWithoutGuessing() throws Exception {
        LegacyRevealFlow.Prepared prepared = flow(new PinState(LegacyStoreFormat.ESP, 2, PIN, 0, 0))
                .prepare();

        assertEquals(LegacyStoreFormat.ESP, prepared.format);
        assertEquals(2, prepared.seedCount);
        assertTrue(prepared.pinRequired);
        assertEquals(0, prepared.remainingMillis);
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
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, -1, 0);
        Seeds seeds = new Seeds();

        try {
            flow(pins).reveal("0000", seeds);
            fail("a damaged budget must not become a free guess");
        } catch (LegacyThrottleException e) {
            assertNull(seeds.boundStamp);
        }
        assertEquals(0, store.saves);
    }

    @Test
    public void aDamagedDeadlineStopsTheRevealBeforeComparing() throws Exception {
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, -1);
        Seeds seeds = new Seeds();

        try {
            flow(pins).reveal(PIN, seeds);
            fail("a damaged deadline must not become no wait at all");
        } catch (LegacyThrottleException e) {
            assertNull(seeds.boundStamp);
        }
    }

    @Test
    public void anAcceptedPinReadsTheSeedsFromTheStoreItCompared() throws Exception {
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed =
                flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0)).reveal(PIN, seeds);

        assertEquals(LegacyPinGate.Status.AUTHORIZED, revealed.status);
        assertEquals(STAMP, seeds.boundStamp);
        assertEquals("{\"runtimeType\":\"mnemonic\"}", revealed.inventory.seeds.get("seed_00112233"));
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aWrongPinReturnsNoSeedsAndCountsTheAttempt() throws Exception {
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed =
                flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 0, 0)).reveal("0000", seeds);

        assertEquals(LegacyPinGate.Status.REJECTED, revealed.status);
        assertNull(revealed.inventory);
        assertNull(seeds.boundStamp);
        assertEquals(1, store.state.failedAttempts);
    }

    @Test
    public void aLockedGateReturnsTheWaitWithoutReadingASeed() throws Exception {
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed =
                flow(new PinState(LegacyStoreFormat.ESP, 1, PIN, 4, 0)).reveal(PIN, seeds);

        assertEquals(LegacyPinGate.Status.LOCKED, revealed.status);
        assertEquals(30 * SECOND, revealed.remainingMillis);
        assertNull(seeds.boundStamp);
    }

    @Test
    public void noHistoricalPinRevealsWithoutASubmittedOne() throws Exception {
        Seeds seeds = new Seeds();

        LegacyRevealFlow.Revealed revealed =
                flow(new PinState(LegacyStoreFormat.ESP, 1, null, 0, 0)).reveal("", seeds);

        assertEquals(LegacyPinGate.Status.NOT_REQUIRED, revealed.status);
        assertEquals(STAMP, seeds.boundStamp);
        assertEquals(0, store.saves);
    }

    @Test
    public void aStoreReplacedBetweenComparisonAndReadIsRefused() throws Exception {
        Seeds seeds = new Seeds();
        seeds.failure = new LegacyReadException("changed");

        try {
            flow(new PinState(LegacyStoreFormat.ESP, 1, null, 0, 0)).reveal("", seeds);
            fail("a replaced store must not serve its seeds");
        } catch (LegacyReadException e) {
            assertEquals("changed", e.code);
        }
    }

    @Test
    public void aRevealOnAStoreThatLostItsSeedsSpendsNoGuess() throws Exception {
        Seeds seeds = new Seeds();

        try {
            flow(new PinState(LegacyStoreFormat.ESP, 0, PIN, 0, 0)).reveal("0000", seeds);
            fail("a seedless store must not be revealed");
        } catch (LegacyReadException e) {
            assertEquals("inconsistent", e.code);
        }
        assertNull(seeds.boundStamp);
        // No seed, no budget: nothing written and no guess spent.
        assertEquals(0, store.saves);
        assertEquals(0, store.state.failedAttempts);
    }

    @Test
    public void aSeedStoreWithoutItsStampIsNeverRead() throws Exception {
        PinState pins = new PinState(LegacyStoreFormat.ESP, 1, null, 0, 0);
        pins.state = new LegacyPinState(LegacyStoreFormat.ESP, 1, null, 0, 0, null);
        Seeds seeds = new Seeds();

        try {
            flow(pins).reveal("", seeds);
            fail("a read with nothing to bind to must be refused");
        } catch (LegacyReadException e) {
            assertEquals("inconsistent", e.code);
        }
        assertNull(seeds.boundStamp);
    }
}
