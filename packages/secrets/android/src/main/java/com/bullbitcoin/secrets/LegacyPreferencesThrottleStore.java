package com.bullbitcoin.secrets;

/**
 * The attempt budget over a synchronous preference file.
 *
 * It lives in its own preferences file, never in the legacy store: no legacy
 * encrypted value is rewritten. `commit()` is requested on every save, so a
 * counted attempt is durable before the caller learns the guess failed.
 */
final class LegacyPreferencesThrottleStore implements LegacyPinThrottle.Store {
    private final LegacyThrottlePreferences preferences;

    LegacyPreferencesThrottleStore(LegacyThrottlePreferences preferences) {
        this.preferences = preferences;
    }

    @Override
    public LegacyPinThrottle.State load() throws LegacyThrottleException {
        return new LegacyPinThrottle.State(
                preferences.failedAttempts(), preferences.lockedUntil(), preferences.seeded());
    }

    @Override
    public void save(LegacyPinThrottle.State state) throws LegacyThrottleException {
        if (!preferences.commit(state.failedAttempts, state.lockedUntilMillis, state.seeded)) {
            throw new LegacyThrottleException("throttle");
        }
    }
}
