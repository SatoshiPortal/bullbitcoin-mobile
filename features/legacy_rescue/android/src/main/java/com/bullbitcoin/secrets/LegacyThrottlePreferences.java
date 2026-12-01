package com.bullbitcoin.secrets;

import java.util.Map;

/**
 * The durable side of the attempt budget, independent of Android.
 *
 * The file is read as raw, untyped entries: whether a record is complete and
 * correctly typed is a property of the record, decided by
 * {@link LegacyPreferencesThrottleStore}, never by a getter's silent default.
 * Only an empty record is a new one; a record that exists in part is damage.
 *
 * Keeping the commit behind this interface lets the host harness prove that an
 * attempt is on disk before it is believed; the Android adapter below it only
 * delegates to SharedPreferences.
 */
interface LegacyThrottlePreferences {
    /** The field that counts wrong comparisons. */
    String FAILED_ATTEMPTS = "failedAttempts";
    /** The field that holds the absolute cooldown deadline. */
    String LOCKED_UNTIL = "lockedUntil";
    /** The field that marks the historical budget as adopted. */
    String SEEDED = "seeded";

    /**
     * Every entry the file holds, exactly as stored, or an empty map when it
     * holds none.
     *
     * Nothing is coerced or defaulted here: a value whose type is not the one
     * this rescue writes is damage, and only the record's reader can say so.
     */
    Map<String, Object> read() throws LegacyThrottleException;

    /** Returns false when the write did not reach disk. */
    boolean commit(int failedAttempts, long lockedUntil, boolean seeded);
}
