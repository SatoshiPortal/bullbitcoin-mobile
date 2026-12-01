package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

/** The attempt budget as the platform sees it: a synchronous, shared commit. */
public class LegacyPreferencesThrottleStoreTest {
    private static LegacyThrottleFixture.Preferences file() {
        return new LegacyThrottleFixture.Preferences();
    }

    @Test
    public void anEmptyFileReadsAsAnUnseededZeroBudget() throws Exception {
        LegacyThrottleFixture.Preferences file = file();

        LegacyPinThrottle.State state = new LegacyPreferencesThrottleStore(file).load();

        assertEquals(0, state.failedAttempts);
        assertEquals(0, state.lockedUntilMillis);
        assertFalse(state.seeded);
    }

    @Test
    public void aSaveIsCommittedSynchronouslyAndSurvivesANewInstance() throws Exception {
        LegacyThrottleFixture.Preferences file = file();
        LegacyPreferencesThrottleStore store = new LegacyPreferencesThrottleStore(file);

        store.save(new LegacyPinThrottle.State(4, 1_090_000L, true));

        assertEquals(1, file.commits);
        assertEquals(4, file.attempts());
        assertEquals(1_090_000L, file.until());
        assertTrue(file.isSeeded());
        // A new process builds a new store over the same file and sees the commit.
        LegacyPinThrottle.State reloaded = new LegacyPreferencesThrottleStore(file).load();
        assertEquals(4, reloaded.failedAttempts);
        assertEquals(1_090_000L, reloaded.lockedUntilMillis);
        assertTrue(reloaded.seeded);
    }

    @Test
    public void aRefusedCommitRaisesInsteadOfReportingSuccess() throws Exception {
        LegacyThrottleFixture.Preferences file = file();
        file.failCommits = true;
        LegacyPreferencesThrottleStore store = new LegacyPreferencesThrottleStore(file);

        try {
            store.save(new LegacyPinThrottle.State(1, 0, true));
            fail("a refused commit must not look like a save");
        } catch (LegacyThrottleException expected) {
            assertEquals("throttle", expected.code);
        }

        assertTrue(file.entries.isEmpty());
    }

    @Test
    public void theThrottleAndTheStoreAgreeAfterAFailedCommit() throws Exception {
        LegacyThrottleFixture.Preferences file = file();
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
        assertEquals(2, file.attempts());
    }

    @Test
    public void aRecordMissingAnySingleFieldIsDamageRatherThanADefault() throws Exception {
        // The three fields are written together and `seeded` says the historical
        // budget was adopted: from then on this record is the only source of
        // the counter and the deadline. A field that disappears is a lost wait
        // or a lost budget, never a default value.
        for (String missing : new String[] {
                LegacyThrottlePreferences.FAILED_ATTEMPTS,
                LegacyThrottlePreferences.LOCKED_UNTIL,
                LegacyThrottlePreferences.SEEDED}) {
            LegacyThrottleFixture.Preferences file = file().with(4, 1_090_000L, true);
            file.entries.remove(missing);

            try {
                new LegacyPreferencesThrottleStore(file).load();
                fail("a record missing " + missing + " must not read as a default");
            } catch (LegacyThrottleException e) {
                assertEquals("throttle", e.code);
            }
        }
    }

    @Test
    public void aWronglyTypedFieldIsDamageRatherThanAClassCastOrADefault() throws Exception {
        Object[][] wrongTypes = {
                {LegacyThrottlePreferences.FAILED_ATTEMPTS, "4"},
                {LegacyThrottlePreferences.FAILED_ATTEMPTS, 4L},
                {LegacyThrottlePreferences.LOCKED_UNTIL, "1090000"},
                {LegacyThrottlePreferences.LOCKED_UNTIL, 1_090_000},
                {LegacyThrottlePreferences.SEEDED, "true"},
                {LegacyThrottlePreferences.SEEDED, 1},
        };
        for (Object[] wrong : wrongTypes) {
            LegacyThrottleFixture.Preferences file = file().with(4, 1_090_000L, true);
            file.entries.put((String) wrong[0], wrong[1]);

            try {
                new LegacyPreferencesThrottleStore(file).load();
                fail("a " + wrong[0] + " stored as " + wrong[1].getClass().getSimpleName()
                        + " must be damage, not a value to read");
            } catch (LegacyThrottleException e) {
                assertEquals("throttle", e.code);
            }
        }
    }

    @Test
    public void aNamespaceThatHoldsAnythingButAWholeRecordIsNotAFreshOne() throws Exception {
        // Only an entirely empty namespace is a new record. A file that already
        // holds something, even a foreign key, is not evidence of a first run.
        LegacyThrottleFixture.Preferences file = file();
        file.entries.put("foreign", "value");

        try {
            new LegacyPreferencesThrottleStore(file).load();
            fail("a non-empty namespace without a whole record is damage");
        } catch (LegacyThrottleException e) {
            assertEquals("throttle", e.code);
        }
    }

    @Test
    public void aCompleteRecordThatNeverAdoptedTheBudgetIsDamage() throws Exception {
        // `seeded` says the historical budget was adopted: this rescue writes it
        // as true on every commit. A complete record that says false was never
        // written by this rescue, and it still carries a running cooldown and a
        // counter. Reading it as a fresh state would clear both, so it is damage
        // even though every field is present and correctly typed.
        LegacyThrottleFixture.Preferences file = file().with(4, 1_090_000L, false);

        try {
            new LegacyPreferencesThrottleStore(file).load();
            fail("a complete record that never adopted the budget must not read as a budget");
        } catch (LegacyThrottleException e) {
            assertEquals("throttle", e.code);
        }

        // Nothing defaulted, nothing written, and the record is left as it was.
        assertEquals(0, file.commits);
        assertEquals(4, file.attempts());
        assertEquals(1_090_000L, file.until());
    }

    @Test
    public void aCompleteUnseededRecordWithNoFailuresIsNotAFreshOne() throws Exception {
        // The same rule with the quietest possible record: all zeroes and
        // seeded=false is still not the empty namespace a first run leaves.
        LegacyThrottleFixture.Preferences file = file().with(0, 0, false);

        try {
            new LegacyPreferencesThrottleStore(file).load();
            fail("a complete record that never adopted the budget is not a fresh one");
        } catch (LegacyThrottleException e) {
            assertEquals("throttle", e.code);
        }
        assertEquals(0, file.commits);
    }
}
