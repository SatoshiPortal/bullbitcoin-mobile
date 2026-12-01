package com.bullbitcoin.secrets;

import android.content.SharedPreferences;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * The rescue's own preference file, next to the legacy store.
 *
 * `commit()` is deliberate: `apply()` returns before the write exists on disk,
 * and an attempt counted only in memory would vanish with the process that
 * guessed wrong. The keys are new, so no historical file is touched.
 *
 * Reading hands back every stored entry untouched. The typed getters
 * `SharedPreferences` offers default a missing key and throw
 * `ClassCastException` on a wrong one; either would let a damaged record pass
 * for a budget, so validation belongs beside the record, not here.
 */
final class AndroidThrottlePreferences implements LegacyThrottlePreferences {
    private final SharedPreferences preferences;

    AndroidThrottlePreferences(SharedPreferences preferences) {
        this.preferences = preferences;
    }

    @Override
    public Map<String, Object> read() throws LegacyThrottleException {
        try {
            return new LinkedHashMap<>(preferences.getAll());
        } catch (RuntimeException e) {
            // A file the platform cannot read is damage, never an empty record:
            // a fresh budget would hand back guesses the old one counted.
            throw new LegacyThrottleException("throttle");
        }
    }

    @Override
    public boolean commit(int failedAttempts, long lockedUntil, boolean seeded) {
        return preferences.edit()
                .putInt(LegacyThrottlePreferences.FAILED_ATTEMPTS, failedAttempts)
                .putLong(LegacyThrottlePreferences.LOCKED_UNTIL, lockedUntil)
                .putBoolean(LegacyThrottlePreferences.SEEDED, seeded)
                .commit();
    }
}
