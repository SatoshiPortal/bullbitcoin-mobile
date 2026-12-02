package com.bullbitcoin.secrets;

import java.util.LinkedHashMap;
import java.util.Map;

/** Deterministic substitutes for the things the throttle borrows from the device. */
final class LegacyThrottleFixture {
    private LegacyThrottleFixture() {}

    /** Behaves like the persisted preferences file, with a switchable commit failure. */
    static final class MemoryStore implements LegacyPinThrottle.Store {
        LegacyPinThrottle.State state = new LegacyPinThrottle.State(0, 0, false);
        int saves;
        boolean failSaves;
        /** Runs inside [load], so a test can land a lock between the read and the adoption. */
        Runnable onLoad;

        @Override
        public LegacyPinThrottle.State load() {
            if (onLoad != null) onLoad.run();
            return state;
        }

        @Override
        public void save(LegacyPinThrottle.State next) throws LegacyThrottleException {
            // The state only moves when the commit is believed to have succeeded.
            if (failSaves) throw new LegacyThrottleException("throttle");
            saves++;
            state = next;
        }
    }

    /**
     * The rescue's own preference file as the platform stores it: raw entries,
     * whatever type each one was written as, and a commit that can fail.
     */
    static final class Preferences implements LegacyThrottlePreferences {
        final Map<String, Object> entries = new LinkedHashMap<>();
        int commits;
        boolean failCommits;

        /** A complete record, as a previous run of this rescue leaves one. */
        Preferences with(int failedAttempts, long lockedUntil, boolean seeded) {
            entries.put(FAILED_ATTEMPTS, failedAttempts);
            entries.put(LOCKED_UNTIL, lockedUntil);
            entries.put(SEEDED, seeded);
            return this;
        }

        int attempts() {
            return (Integer) entries.get(FAILED_ATTEMPTS);
        }

        long until() {
            return (Long) entries.get(LOCKED_UNTIL);
        }

        boolean isSeeded() {
            return (Boolean) entries.get(SEEDED);
        }

        @Override
        public Map<String, Object> read() {
            return new LinkedHashMap<>(entries);
        }

        @Override
        public boolean commit(int failedAttempts, long lockedUntil, boolean seeded) {
            if (failCommits) return false;
            commits++;
            with(failedAttempts, lockedUntil, seeded);
            return true;
        }
    }

    static final class Clock implements LegacyPinThrottle.Clock {
        long now;

        Clock(long now) {
            this.now = now;
        }

        @Override
        public long nowMillis() {
            return now;
        }
    }
}
