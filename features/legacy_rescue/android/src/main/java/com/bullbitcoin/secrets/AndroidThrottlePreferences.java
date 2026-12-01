package com.bullbitcoin.secrets;

import android.content.SharedPreferences;

/**
 * The rescue's own preference file, next to the legacy store.
 *
 * `commit()` is deliberate: `apply()` returns before the write exists on disk,
 * and an attempt counted only in memory would vanish with the process that
 * guessed wrong. The keys are new, so no historical file is touched.
 */
final class AndroidThrottlePreferences implements LegacyThrottlePreferences {
    private static final String FAILED_ATTEMPTS = "failedAttempts";
    private static final String LOCKED_UNTIL = "lockedUntil";
    private static final String SEEDED = "seeded";

    private final SharedPreferences preferences;

    AndroidThrottlePreferences(SharedPreferences preferences) {
        this.preferences = preferences;
    }

    @Override
    public int failedAttempts() {
        return preferences.getInt(FAILED_ATTEMPTS, 0);
    }

    @Override
    public long lockedUntil() {
        return preferences.getLong(LOCKED_UNTIL, 0);
    }

    @Override
    public boolean seeded() {
        return preferences.getBoolean(SEEDED, false);
    }

    @Override
    public boolean commit(int failedAttempts, long lockedUntil, boolean seeded) {
        return preferences.edit()
                .putInt(FAILED_ATTEMPTS, failedAttempts)
                .putLong(LOCKED_UNTIL, lockedUntil)
                .putBoolean(SEEDED, seeded)
                .commit();
    }
}
