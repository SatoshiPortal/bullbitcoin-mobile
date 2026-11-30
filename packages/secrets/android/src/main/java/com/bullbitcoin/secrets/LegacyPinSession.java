package com.bullbitcoin.secrets;

/**
 * The prepare/authorize sequence: read the historical PIN state, adopt the
 * historical budget once, then compare.
 *
 * It lives apart from the plugin so a host JVM test can prove the order that
 * matters: the PIN state is read and validated before the throttle is seeded
 * or a guess is compared. A damaged counter or deadline therefore fails the
 * call with nothing written and no grant issued. The grant comes from the
 * request's {@link LegacyAuthorizeTicket}: the session never mints one of its
 * own, and a request that outlived a lock gets none.
 */
final class LegacyPinSession {
    /** What `prepare` reports: everything about the store but its PIN. */
    static final class Prepared {
        final LegacyStoreFormat format;
        final int seedCount;
        final boolean pinRequired;
        final long remainingMillis;

        Prepared(LegacyStoreFormat format, int seedCount, boolean pinRequired,
                long remainingMillis) {
            this.format = format;
            this.seedCount = seedCount;
            this.pinRequired = pinRequired;
            this.remainingMillis = remainingMillis;
        }
    }

    private final LegacyKeystoreReader reader;
    private final LegacyPinThrottle.Store store;
    private final LegacyPinThrottle.Clock clock;

    LegacyPinSession(LegacyKeystoreReader reader, LegacyPinThrottle.Store store,
            LegacyPinThrottle.Clock clock) {
        this.reader = reader;
        this.store = store;
        this.clock = clock;
    }

    /**
     * The store's shape and remaining wait, with the historical counter
     * adopted once so a budget that was already spent is still honoured.
     */
    Prepared prepare() throws LegacyReadException, LegacyThrottleException {
        LegacyPinState state = reader.readPinState();
        if (state.seedCount <= 0) {
            // A historical store with no seed has nothing to rescue, and an
            // empty inventory must never look like a completed preparation.
            throw new LegacyReadException("inconsistent");
        }
        if (!state.pinRequired) {
            return new Prepared(state.format, state.seedCount, false, 0);
        }
        LegacyPinGate gate = gate();
        gate.seed(state.failedAttempts, state.lockedUntilMillis);
        return new Prepared(state.format, state.seedCount, true, gate.remainingMillis());
    }

    /**
     * The comparison's outcome, or an exception when the store could not be
     * read: an unreadable counter or deadline is never a free guess.
     */
    LegacyPinGate.Outcome authorize(String candidate, LegacyAuthorizeTicket ticket)
            throws LegacyReadException, LegacyThrottleException {
        LegacyPinState state = reader.readPinState();
        if (state.seedCount <= 0) {
            // A store prepared with seeds and replaced by one without any must
            // not spend a guess, adopt or reset a budget, or mint a grant: no
            // grant could ever be bound to an inventory that holds nothing.
            throw new LegacyReadException("inconsistent");
        }
        if (state.stamp == null) {
            // Nothing decryptable to bind the grant to: never authorize.
            throw new LegacyReadException("inconsistent");
        }
        LegacyPinGate gate = gate();
        if (state.pinRequired) {
            gate.seed(state.failedAttempts, state.lockedUntilMillis);
        }
        // The ticket decides whether a grant is still permitted: a correct
        // comparison that finished after a lock must not mint one. The grant is
        // bound to the store these values came from.
        return gate.authorize(state.storedPin, candidate, ticket, state.stamp);
    }

    private LegacyPinGate gate() throws LegacyThrottleException {
        return new LegacyPinGate(new LegacyPinThrottle(store, clock));
    }
}
