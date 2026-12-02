package com.bullbitcoin.secrets;

/**
 * The persistent guess budget for the historical PIN.
 *
 * The plugin owns one instance per engine; the state it guards is shared by
 * every engine through {@link Store}, so a restart or a second engine reads
 * the same counter and the same deadline. Seeding happens once: after that the
 * store is the only source of truth, and only a correct comparison resets it.
 *
 * Every change is committed before it is believed. A store that cannot commit
 * raises, and the caller refuses the attempt rather than comparing a guess
 * that was not counted.
 */
final class LegacyPinThrottle {
    /** One persisted snapshot. */
    static final class State {
        final int failedAttempts;
        final long lockedUntilMillis;
        final boolean seeded;

        State(int failedAttempts, long lockedUntilMillis, boolean seeded) {
            this.failedAttempts = failedAttempts;
            this.lockedUntilMillis = lockedUntilMillis;
            this.seeded = seeded;
        }
    }

    /** The durable side: one small record, written synchronously. */
    interface Store {
        State load() throws LegacyThrottleException;

        void save(State state) throws LegacyThrottleException;
    }

    /** The wall clock, injectable so a host test can prove the cooldown. */
    interface Clock {
        long nowMillis();
    }

    /** The counter saturates here; a further failure keeps the same budget. */
    static final int MAX_ATTEMPTS = Integer.MAX_VALUE;

    private final Store store;
    private final Clock clock;
    private State state;

    LegacyPinThrottle(Store store, Clock clock) throws LegacyThrottleException {
        this.store = store;
        this.clock = clock;
        this.state = store.load();
        if (state.failedAttempts < 0 || state.lockedUntilMillis < 0) {
            // Our own record is damaged: refuse to compare rather than read a
            // negative budget as no budget at all.
            throw new LegacyThrottleException("throttle");
        }
    }

    int failedAttempts() {
        return state.failedAttempts;
    }

    long remainingMillis() {
        return Math.max(0, state.lockedUntilMillis - clock.nowMillis());
    }

    boolean isLocked() {
        return remainingMillis() > 0;
    }

    /**
     * Adopts the previous app's counter and deadline, once.
     *
     * The old build never persisted a deadline, only a counter, and showed the
     * full cooldown again on every launch. Seeding therefore starts the
     * cooldown now when the counter is beyond the free attempts, and never
     * recomputes it afterwards: a restart must not extend a wait that is
     * already running.
     */
    void seedOnce(int historicalAttempts, long historicalLockedUntilMillis)
            throws LegacyThrottleException {
        if (state.seeded) return;
        if (historicalAttempts < 0 || historicalLockedUntilMillis < 0) {
            // The reader rejects these, so reaching here means a caller is
            // inventing a budget; refuse instead of clamping it to zero.
            throw new LegacyThrottleException("throttle");
        }
        int attempts = historicalAttempts;
        long now = clock.nowMillis();
        long lockedUntil = 0;
        if (historicalLockedUntilMillis > now) {
            lockedUntil = historicalLockedUntilMillis;
        } else if (LegacyPinPolicy.cooldownMillis(attempts) > 0) {
            lockedUntil = now + LegacyPinPolicy.cooldownMillis(attempts);
        }
        persist(new State(attempts, lockedUntil, true));
    }

    /** Counts one wrong comparison and starts the next cooldown. */
    void recordFailure() throws LegacyThrottleException {
        // Saturating, never wrapping: `Integer.MAX_VALUE + 1` is negative, and
        // a negative counter reads as no cooldown at all.
        int attempts = state.failedAttempts == MAX_ATTEMPTS
                ? MAX_ATTEMPTS
                : state.failedAttempts + 1;
        long until = clock.nowMillis() + LegacyPinPolicy.cooldownMillis(attempts);
        persist(new State(attempts, until, true));
    }

    /** Clears the counter, after a comparison the caller already accepted. */
    void recordSuccess() throws LegacyThrottleException {
        persist(new State(0, 0, true));
    }

    private void persist(State next) throws LegacyThrottleException {
        // Commit first: a failed write leaves the in-memory state exactly as
        // the store still has it, so the caller's refusal matches the disk.
        store.save(next);
        state = next;
    }
}
