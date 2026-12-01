package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

/** The attempt budget as the platform sees it: a synchronous, shared commit. */
public class LegacyPreferencesThrottleStoreTest {
    /** Stands in for the preferences file, including a commit that can fail. */
    private static final class File implements LegacyThrottlePreferences {
        int failedAttempts;
        long lockedUntil;
        boolean seeded;
        int commits;
        boolean failCommits;

        @Override
        public int failedAttempts() {
            return failedAttempts;
        }

        @Override
        public long lockedUntil() {
            return lockedUntil;
        }

        @Override
        public boolean seeded() {
            return seeded;
        }

        @Override
        public boolean commit(int failedAttempts, long lockedUntil, boolean seeded) {
            if (failCommits) return false;
            commits++;
            this.failedAttempts = failedAttempts;
            this.lockedUntil = lockedUntil;
            this.seeded = seeded;
            return true;
        }
    }

    @Test
    public void anEmptyFileReadsAsAnUnseededZeroBudget() throws Exception {
        File file = new File();

        LegacyPinThrottle.State state = new LegacyPreferencesThrottleStore(file).load();

        assertEquals(0, state.failedAttempts);
        assertEquals(0, state.lockedUntilMillis);
        assertFalse(state.seeded);
    }

    @Test
    public void aSaveIsCommittedSynchronouslyAndSurvivesANewInstance() throws Exception {
        File file = new File();
        LegacyPreferencesThrottleStore store = new LegacyPreferencesThrottleStore(file);

        store.save(new LegacyPinThrottle.State(4, 1_090_000L, true));

        assertEquals(1, file.commits);
        assertEquals(4, file.failedAttempts);
        assertEquals(1_090_000L, file.lockedUntil);
        assertTrue(file.seeded);
        // A new process builds a new store over the same file and sees the commit.
        LegacyPinThrottle.State reloaded = new LegacyPreferencesThrottleStore(file).load();
        assertEquals(4, reloaded.failedAttempts);
        assertEquals(1_090_000L, reloaded.lockedUntilMillis);
        assertTrue(reloaded.seeded);
    }

    @Test
    public void aRefusedCommitRaisesInsteadOfReportingSuccess() throws Exception {
        File file = new File();
        file.failCommits = true;
        LegacyPreferencesThrottleStore store = new LegacyPreferencesThrottleStore(file);

        try {
            store.save(new LegacyPinThrottle.State(1, 0, true));
            fail("a refused commit must not look like a save");
        } catch (LegacyThrottleException expected) {
            assertEquals("throttle", expected.code);
        }

        assertEquals(0, file.failedAttempts);
        assertFalse(file.seeded);
    }

    @Test
    public void theThrottleAndTheStoreAgreeAfterAFailedCommit() throws Exception {
        File file = new File();
        LegacyThrottleFixture.Clock clock = new LegacyThrottleFixture.Clock(1_000_000L);
        LegacyPinThrottle throttle = new LegacyPinThrottle(
                new LegacyPreferencesThrottleStore(file), clock);
        throttle.seedOnce(2, 0);
        file.failCommits = true;

        try {
            throttle.recordFailure();
            fail("a failed commit must not be believed");
        } catch (LegacyThrottleException expected) {
            assertEquals("throttle", expected.code);
        }

        assertEquals(2, throttle.failedAttempts());
        assertEquals(2, file.failedAttempts);
    }
}
