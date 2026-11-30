package com.bullbitcoin.secrets;

/**
 * The durable side of the attempt budget, independent of Android.
 *
 * Keeping the commit behind this interface lets the host harness prove that an
 * attempt is on disk before it is believed; the Android adapter below it only
 * delegates to SharedPreferences.
 */
interface LegacyThrottlePreferences {
    int failedAttempts();

    long lockedUntil();

    boolean seeded();

    /** Returns false when the write did not reach disk. */
    boolean commit(int failedAttempts, long lockedUntil, boolean seeded);
}
