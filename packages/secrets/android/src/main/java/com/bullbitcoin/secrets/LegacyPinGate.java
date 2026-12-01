package com.bullbitcoin.secrets;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

/**
 * Compares a submitted PIN against the stored one under the historical attempt
 * policy.
 *
 * The throttle is consulted before the comparison, so a locked gate never
 * compares a guess — that is what keeps a cooldown from being probed. The
 * stored PIN is passed in and never retained by this class.
 */
final class LegacyPinGate {
    enum Status {
        /** No historical PIN is configured; the guess is not compared. */
        NOT_REQUIRED,
        AUTHORIZED,
        REJECTED,
        LOCKED,
        /** The attempt could not be counted: no comparison is accepted. */
        FAILED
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
     * Called from `prepare` and again from `reveal`, so an attempt is always
     * counted against the same budget even if the caller skipped the
     * preparation step.
     */
    void seed(int historicalAttempts, long historicalLockedUntilMillis)
            throws LegacyThrottleException {
        throttle.seedOnce(historicalAttempts, historicalLockedUntilMillis);
    }

    /**
     * Compares the guess, if the store has a PIN, and counts the attempt.
     *
     * A missing PIN is not an unreadable one: the reader throws instead of
     * returning null when it cannot decrypt the entry.
     */
    Status authorize(String storedPin, String candidate) {
        if (storedPin == null) return Status.NOT_REQUIRED;
        try {
            if (throttle.isLocked()) return Status.LOCKED;
            if (matcher.matches(storedPin, candidate)) {
                throttle.recordSuccess();
                return Status.AUTHORIZED;
            }
            throttle.recordFailure();
            if (throttle.isLocked()) return Status.LOCKED;
            return Status.REJECTED;
        } catch (LegacyThrottleException e) {
            // Fail closed: an uncounted comparison cannot authorize.
            return Status.FAILED;
        }
    }
}
