package com.bullbitcoin.secrets;

/**
 * The attempt policy the previous app enforced.
 *
 * Three guesses are free; every further failure adds thirty seconds. The
 * same formula reads a historical counter, so a user arriving with six
 * failures is asked to wait as long as the old build would have asked.
 */
final class LegacyPinPolicy {
    static final int FREE_ATTEMPTS = 3;
    static final long STEP_MILLIS = 30_000L;
    /** Only a damaged counter can reach this; support is the remedy past a day. */
    static final long MAX_COOLDOWN_MILLIS = 24L * 60L * 60L * 1000L;

    private LegacyPinPolicy() {}

    static long cooldownMillis(int attempts) {
        if (attempts <= FREE_ATTEMPTS) return 0;
        long millis = (attempts - (long) FREE_ATTEMPTS) * STEP_MILLIS;
        return Math.min(millis, MAX_COOLDOWN_MILLIS);
    }
}
