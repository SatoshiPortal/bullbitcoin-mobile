package com.bullbitcoin.secrets;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

/**
 * Compares a submitted PIN against the stored one under the historical
 * attempt policy, and issues the grant a read needs.
 *
 * The throttle is consulted before the comparison, so a locked gate never
 * compares a guess — that is what keeps a cooldown from being probed. The
 * stored PIN is passed in and never retained by this class. The grant comes
 * from the request's {@link LegacyAuthorizeTicket}, never from this object:
 * a comparison that outlived a lock reports [Status.REVOKED] instead of
 * minting one.
 */
final class LegacyPinGate {
    enum Status {
        /** No historical PIN is configured; the grant is issued without a comparison. */
        NOT_REQUIRED,
        AUTHORIZED,
        REJECTED,
        LOCKED,
        /** The attempt could not be counted; no grant is issued. */
        FAILED,
        /**
         * The PIN was accepted, but the request outlived a revocation: the
         * comparison and its accounting stand, the grant does not.
         */
        REVOKED
    }

    static final class Outcome {
        final Status status;
        final long remainingMillis;
        final String grant;

        Outcome(Status status, long remainingMillis, String grant) {
            this.status = status;
            this.remainingMillis = remainingMillis;
            this.grant = grant;
        }
    }

    interface Matcher {
        boolean matches(String storedPin, String candidate);
    }

    /** Constant-time for equal-length inputs; the length is not a secret. */
    static boolean constantTimeEquals(String storedPin, String candidate) {
        if (storedPin == null || candidate == null) return false;
        return MessageDigest.isEqual(
                storedPin.getBytes(StandardCharsets.UTF_8),
                candidate.getBytes(StandardCharsets.UTF_8));
    }

    private final LegacyPinThrottle throttle;
    private final Matcher matcher;

    LegacyPinGate(LegacyPinThrottle throttle) {
        this(throttle, LegacyPinGate::constantTimeEquals);
    }

    LegacyPinGate(LegacyPinThrottle throttle, Matcher matcher) {
        this.throttle = throttle;
        this.matcher = matcher;
    }

    long remainingMillis() {
        return throttle.remainingMillis();
    }

    int failedAttempts() {
        return throttle.failedAttempts();
    }

    /**
     * Adopts the historical counter once, before the first comparison.
     *
     * Called from `prepare` and again from `authorize`, so an attempt is
     * always counted against the same budget even if the caller skipped the
     * preparation step.
     */
    void seed(int historicalAttempts, long historicalLockedUntilMillis)
            throws LegacyThrottleException {
        throttle.seedOnce(historicalAttempts, historicalLockedUntilMillis);
    }

    /**
     * Compares and, when it accepts, mints a grant bound to [storeStamp].
     *
     * [storeStamp] names the exact store the PIN was authenticated against, so
     * a later read can prove it opens the same bytes before decrypting.
     */
    Outcome authorize(String storedPin, String candidate, LegacyAuthorizeTicket ticket,
            String storeStamp) {
        if (storedPin == null) {
            // Nothing to compare and no lockout to inherit: a missing PIN is
            // not an unreadable one (the reader throws instead of returning
            // null when it cannot decrypt the entry).
            String grant = ticket.mint(storeStamp);
            return grant == null
                    ? new Outcome(Status.REVOKED, 0, null)
                    : new Outcome(Status.NOT_REQUIRED, 0, grant);
        }
        try {
            if (throttle.isLocked()) {
                return new Outcome(Status.LOCKED, throttle.remainingMillis(), null);
            }
            if (matcher.matches(storedPin, candidate)) {
                throttle.recordSuccess();
                // The comparison stands — a correct PIN resets a budget the
                // policy says it resets — but the grant needs an unrevoked
                // ticket. Minting after a lock would resurrect it.
                String grant = ticket.mint(storeStamp);
                return grant == null
                        ? new Outcome(Status.REVOKED, 0, null)
                        : new Outcome(Status.AUTHORIZED, 0, grant);
            }
            throttle.recordFailure();
            if (throttle.isLocked()) {
                return new Outcome(Status.LOCKED, throttle.remainingMillis(), null);
            }
            return new Outcome(Status.REJECTED, 0, null);
        } catch (LegacyThrottleException e) {
            // Fail closed: an uncounted comparison cannot authorize, and an
            // existing grant is left untouched rather than trusted further.
            return new Outcome(Status.FAILED, 0, null);
        }
    }
}
