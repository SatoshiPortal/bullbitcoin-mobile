package com.bullbitcoin.secrets;

import java.util.Map;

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
        Map<String, Object> record = preferences.read();
        if (record.isEmpty()) {
            // Only an entirely empty namespace is a new record: nothing was
            // ever written here, so there is no budget to lose.
            return new LegacyPinThrottle.State(0, 0, false);
        }
        Object failedAttempts = record.get(LegacyThrottlePreferences.FAILED_ATTEMPTS);
        Object lockedUntil = record.get(LegacyThrottlePreferences.LOCKED_UNTIL);
        Object seeded = record.get(LegacyThrottlePreferences.SEEDED);
        if (!(failedAttempts instanceof Integer)
                || !(lockedUntil instanceof Long)
                || !(seeded instanceof Boolean)) {
            // The three fields are written together and `seeded` marks the
            // historical budget as adopted: from then on this record is the
            // only source of the counter and the deadline. A field that is
            // missing, or stored as another type, is damage. Defaulting it
            // would clear a wait or a budget the record still owes, and a cast
            // would turn the same damage into a crash.
            throw new LegacyThrottleException("throttle");
        }
        if (!(Boolean) seeded) {
            // This rescue commits `seeded = true` on every save. A complete
            // record that says false was never written by it, and the record
            // still carries the counter and the deadline it holds: reading it
            // as a fresh state would erase a running cooldown. It is damage,
            // like a missing field, not an unseeded budget.
            throw new LegacyThrottleException("throttle");
        }
        return new LegacyPinThrottle.State(
                (Integer) failedAttempts, (Long) lockedUntil, true);
    }

    @Override
    public void save(LegacyPinThrottle.State state) throws LegacyThrottleException {
        if (!preferences.commit(state.failedAttempts, state.lockedUntilMillis, state.seeded)) {
            throw new LegacyThrottleException("throttle");
        }
    }
}
