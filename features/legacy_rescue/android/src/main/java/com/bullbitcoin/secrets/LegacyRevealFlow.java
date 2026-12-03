package com.bullbitcoin.secrets;

/**
 * The two calls one preparation makes: report what the store needs, then reveal it.
 *
 * `prepare` reads the historical PIN state and adopts its attempt budget once,
 * so the screen knows whether a PIN is required and how long a cooldown has
 * left without decrypting a single seed. It registers a session bound to the
 * store it read and reports that session's handle; `reveal` takes the handle,
 * compares the submitted PIN against the historical one, and reads the
 * whitelisted seeds from the exact store the preparation read. A store replaced
 * in between is refused, and the session that saw the replacement is failed
 * closed rather than allowed to rebuild itself from a later read.
 *
 * The flow holds no state of its own: every handle lives in
 * {@link LegacyRevealSessions}, so a second preparation of the same engine
 * cannot overwrite the store an earlier one read. It lives apart from the
 * plugin so a host JVM test can prove the order that matters: the PIN state is
 * read and validated before the throttle is seeded or a guess is compared, and
 * a session that ended is asked again before each of those effects.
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

    /**
     * Whether the engine still admits the call that is running.
     *
     * `lock` and detachment end an admission, and the reader may already be
     * inside a call when they do. Each phase that reads, writes or decrypts is
     * guarded by a fresh answer, so revoked work stops before its next effect
     * instead of only losing its answer.
     */
    interface Admission {
        boolean isCurrent();
    }

    /** What `prepare` reports: everything about the store but its PIN. */
    static final class Prepared {
        final LegacyStoreFormat format;
        final int seedCount;
        final boolean pinRequired;
        final long remainingMillis;
        /** The store this preparation read, as bound to [handle]. */
        final String storeStamp;
        /** The opaque handle `reveal` and `lock` take back. */
        final long handle;

        Prepared(LegacyStoreFormat format, int seedCount, boolean pinRequired,
                long remainingMillis, String storeStamp, long handle) {
            this.format = format;
            this.seedCount = seedCount;
            this.pinRequired = pinRequired;
            this.remainingMillis = remainingMillis;
            this.storeStamp = storeStamp;
            this.handle = handle;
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
    private final LegacyRevealSessions sessions;

    LegacyRevealFlow(PinStateSource pins, LegacyPinThrottle.Store store,
            LegacyPinThrottle.Clock clock, LegacyRevealSessions sessions) {
        this.pins = pins;
        this.store = store;
        this.clock = clock;
        this.sessions = sessions;
    }

    /**
     * The store's shape and remaining wait, with the historical counter
     * adopted once so a budget that was already spent is still honoured.
     *
     * A state with seeds but no stamp cannot bind a reveal, so it is refused
     * before a handle exists and before any budget is written; one whose
     * admission ended while it read is refused too, and registers nothing.
     */
    Prepared prepare() throws LegacyReadException, LegacyThrottleException {
        LegacyRevealFlow.Admission admission = sessions.admission();
        if (!admission.isCurrent()) {
            // The engine detached before this call: it must not even read the
            // historical PIN or adopt its budget.
            throw new LegacyReadException("denied");
        }
        if (!sessions.admitsNewSession()) {
            // The registry is at its bound. Refuse before the expensive read,
            // so an answer that never reaches Dart cannot grow it further.
            throw new LegacyReadException("denied");
        }
        LegacyPinState state = pins.readPinState();
        if (!admission.isCurrent()) {
            // The engine detached while the store was read. Stop before the
            // budget write and before a handle could be registered.
            throw new LegacyReadException("denied");
        }
        if (state.seedCount <= 0) {
            // A historical store with no seed has nothing to rescue, and an
            // empty inventory must never look like a completed preparation.
            throw new LegacyReadException("inconsistent");
        }
        if (state.stamp == null) {
            // A prepared rescue is bound to the store it read; with no stamp
            // there is nothing to bind. Refuse before any budget write rather
            // than authorize a session that cannot be bound.
            throw new LegacyReadException("inconsistent");
        }
        // A counter or deadline the historical record cannot hold is damage,
        // adopted or not: it must never become "no budget at all".
        requireSoundBudget(state);
        long remaining = 0;
        if (state.pinRequired) {
            LegacyPinGate gate = gate();
            if (!admission.isCurrent()) {
                // The engine detached while the throttle record was loaded.
                // Adoption is a persistent write: it must not happen for a
                // request that can deliver nothing.
                throw new LegacyReadException("denied");
            }
            // Adopting the historical budget is a persistent write: it happens
            // before the first comparison, and only once.
            gate.seed(state.failedAttempts, state.lockedUntilMillis);
            remaining = gate.remainingMillis();
        }
        // Registration re-reads the engine's admission under its own monitor: a
        // detach that lands between the checks above and this line refuses the
        // handle, and one that lands after it removes the session.
        long handle = sessions.open(state.stamp);
        return new Prepared(state.format, state.seedCount, state.pinRequired,
                remaining, state.stamp, handle);
    }

    /**
     * The comparison's outcome, and the seeds when it accepted the guess.
     *
     * The stored PIN never leaves this call, and a damaged counter or deadline
     * refuses the attempt instead of becoming a free guess. Only a session the
     * engine still admits may reveal: an unknown, locked or detached handle is
     * denied before the PIN state is read, and one that stopped being admitted
     * while the state was read is denied again before the gate is built.
     */
    Revealed reveal(long preparation, String candidate, SeedSource seeds)
            throws LegacyReadException, LegacyThrottleException {
        LegacyRevealSessions.Session session = sessions.admit(preparation);
        LegacyPinState state;
        try {
            state = pins.readPinState();
        } catch (LegacyReadException e) {
            // A read that reports the store changed means this session's store
            // is gone; it must not stay usable for whatever is there now.
            throw failClosedIfChanged(preparation, e);
        }
        if (!sessions.isOpen(preparation)) {
            // The session was locked or the engine detached while the state
            // was read. Stop here: no gate, no throttle write, no seed.
            throw new LegacyReadException("denied");
        }
        if (state.seedCount <= 0) {
            // A store replaced by one without any seed must not spend a guess,
            // adopt or reset a budget, or reveal a partial inventory.
            throw new LegacyReadException("inconsistent");
        }
        // A damaged historical budget is refused before the gate, whether or
        // not the rescue's own record was already adopted: it must never be
        // read as no wait at all.
        requireSoundBudget(state);
        if (!session.storeStamp.equals(state.stamp)) {
            // The seed count alone cannot tell these stores apart: compare the
            // store itself, before a guess is compared or a budget written.
            // This session read a store that is gone; it keeps no authority to
            // rebuild from the one that replaced it.
            sessions.fail(preparation);
            throw new LegacyReadException("changed");
        }
        LegacyPinGate gate = gate();
        if (!sessions.isOpen(preparation)) {
            // The session ended while the throttle record was loaded. Its
            // adoption and its comparison are both effects: neither may follow.
            throw new LegacyReadException("denied");
        }
        if (state.pinRequired) {
            gate.seed(state.failedAttempts, state.lockedUntilMillis);
        }
        if (!sessions.isOpen(preparation)) {
            // Immediately before the comparison, which may count a guess and
            // reset a budget: a lock that landed during the adoption stops it.
            throw new LegacyReadException("denied");
        }
        LegacyPinGate.Status status = gate.authorizeAny(state.storedPins, candidate);
        if (status != LegacyPinGate.Status.AUTHORIZED
                && status != LegacyPinGate.Status.NOT_REQUIRED) {
            return new Revealed(status, gate.remainingMillis(), null);
        }
        if (!sessions.isOpen(preparation)) {
            // Reading the seed is the last effect. A lock that landed after the
            // comparison stops it here; one that lands even later is caught by
            // the delivery gate before Dart ever sees the value.
            throw new LegacyReadException("denied");
        }
        LegacyKeystoreReader.SeedInventory inventory;
        try {
            inventory = seeds.readSeeds(session.storeStamp);
        } catch (LegacyReadException e) {
            throw failClosedIfChanged(preparation, e);
        }
        return new Revealed(status, 0, inventory);
    }

    /**
     * Fails a reveal's handle when the store it is bound to is reported gone.
     *
     * Only `changed` is permanent: a locked, unavailable or damaged store is
     * retryable, and failing the handle there would turn it into a dead
     * session. Any other code propagates unchanged.
     */
    private LegacyReadException failClosedIfChanged(long preparation, LegacyReadException e) {
        if ("changed".equals(e.code)) sessions.fail(preparation);
        return e;
    }

    private LegacyPinGate gate() throws LegacyThrottleException {
        return new LegacyPinGate(new LegacyPinThrottle(store, clock));
    }

    /**
     * Refuses a historical budget the old build could not have stored.
     *
     * Adoption happens once, so after it the throttle no longer looks at these
     * two fields; a negative value would otherwise be ignored for the rest of
     * the rescue's life. Checking them here keeps a damaged read from becoming
     * a free guess on the reveal that follows an earlier preparation.
     */
    private static void requireSoundBudget(LegacyPinState state) throws LegacyThrottleException {
        if (state.failedAttempts < 0 || state.lockedUntilMillis < 0) {
            throw new LegacyThrottleException("throttle");
        }
    }
}
