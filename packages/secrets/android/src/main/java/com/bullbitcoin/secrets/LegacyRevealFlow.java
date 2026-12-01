package com.bullbitcoin.secrets;

/**
 * The two calls the rescue makes: report what the store needs, then reveal it.
 *
 * `prepare` reads the historical PIN state and adopts its attempt budget once,
 * so the screen knows whether a PIN is required and how long a cooldown has
 * left without decrypting a single seed. `reveal` compares the submitted PIN
 * against the historical one, then reads the whitelisted seeds from the exact
 * store the comparison was made on.
 *
 * It lives apart from the plugin so a host JVM test can prove the order that
 * matters: the PIN state is read and validated before the throttle is seeded
 * or a guess is compared, so a damaged counter or deadline fails the call with
 * nothing written.
 */
final class LegacyRevealFlow {
    /** The slow read every call begins with, behind an interface so a host test can suspend it. */
    interface PinStateSource {
        LegacyPinState readPinState() throws LegacyReadException;
    }

    /** The seed read, bound to the store stamp the PIN was compared against. */
    interface SeedSource {
        LegacyKeystoreReader.SeedInventory readSeeds(String storeStamp)
                throws LegacyReadException;
    }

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

    /**
     * One comparison's outcome.
     *
     * [inventory] is present only when the comparison accepted the guess: every
     * other status carries no seed at all.
     */
    static final class Revealed {
        final LegacyPinGate.Status status;
        final long remainingMillis;
        final LegacyKeystoreReader.SeedInventory inventory;

        Revealed(LegacyPinGate.Status status, long remainingMillis,
                LegacyKeystoreReader.SeedInventory inventory) {
            this.status = status;
            this.remainingMillis = remainingMillis;
            this.inventory = inventory;
        }
    }

    private final PinStateSource pins;
    private final LegacyPinThrottle.Store store;
    private final LegacyPinThrottle.Clock clock;

    LegacyRevealFlow(PinStateSource pins, LegacyPinThrottle.Store store,
            LegacyPinThrottle.Clock clock) {
        this.pins = pins;
        this.store = store;
        this.clock = clock;
    }

    /**
     * The store's shape and remaining wait, with the historical counter
     * adopted once so a budget that was already spent is still honoured.
     */
    Prepared prepare() throws LegacyReadException, LegacyThrottleException {
        LegacyPinState state = pins.readPinState();
        if (state.seedCount <= 0) {
            // A historical store with no seed has nothing to rescue, and an
            // empty inventory must never look like a completed preparation.
            throw new LegacyReadException("inconsistent");
        }
        if (!state.pinRequired) {
            return new Prepared(state.format, state.seedCount, false, 0);
        }
        LegacyPinGate gate = gate();
        // Adopting the historical budget is a persistent write: it happens
        // before the first comparison, and only once.
        gate.seed(state.failedAttempts, state.lockedUntilMillis);
        return new Prepared(state.format, state.seedCount, true,
                gate.remainingMillis());
    }

    /**
     * The comparison's outcome, and the seeds when it accepted the guess.
     *
     * The stored PIN never leaves this call, and a damaged counter or deadline
     * refuses the attempt instead of becoming a free guess. The seeds are read
     * only after the comparison accepted, and only from the store the PIN state
     * was read from: a store replaced in between is refused.
     */
    Revealed reveal(String candidate, SeedSource seeds)
            throws LegacyReadException, LegacyThrottleException {
        LegacyPinState state = pins.readPinState();
        if (state.seedCount <= 0) {
            // A store replaced by one without any seed must not spend a guess,
            // adopt or reset a budget, or reveal a partial inventory.
            throw new LegacyReadException("inconsistent");
        }
        LegacyPinGate gate = gate();
        if (state.pinRequired) {
            // A reveal may be the first call if a screen skipped prepare.
            gate.seed(state.failedAttempts, state.lockedUntilMillis);
        }
        LegacyPinGate.Status status = gate.authorize(state.storedPin, candidate);
        if (status != LegacyPinGate.Status.AUTHORIZED
                && status != LegacyPinGate.Status.NOT_REQUIRED) {
            return new Revealed(status, gate.remainingMillis(), null);
        }
        if (state.stamp == null) {
            // Nothing decryptable to bind the read to: never reveal.
            throw new LegacyReadException("inconsistent");
        }
        return new Revealed(status, 0, seeds.readSeeds(state.stamp));
    }

    private LegacyPinGate gate() throws LegacyThrottleException {
        return new LegacyPinGate(new LegacyPinThrottle(store, clock));
    }
}
