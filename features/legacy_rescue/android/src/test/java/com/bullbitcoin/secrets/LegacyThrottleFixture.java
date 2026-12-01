package com.bullbitcoin.secrets;

/** Deterministic substitutes for the two things the throttle borrows from the device. */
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
