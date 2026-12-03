package com.bullbitcoin.secrets;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * The stored PIN, which must never leave this package or be retained.
 *
 * Only {@link LegacyRevealFlow#reveal} reads {@link #storedPin}, compares it
 * and lets the reference go. It is never returned over the channel, never
 * logged and never cached on the plugin.
 */
final class LegacyPinState {
    final LegacyStoreFormat format;
    final int seedCount;
    final boolean pinRequired;
    final String storedPin;
    /**
     * Every distinct PIN the store holds. A store interrupted between two
     * layouts can keep one per layout, and which one the user last set cannot
     * be told from the files, so each of them opens the rescue.
     */
    final List<String> storedPins;
    final int failedAttempts;
    final long lockedUntilMillis;
    /**
     * The digest of the store these values were read from.
     *
     * A reveal is bound to it: the seed read must find the same bytes before it
     * decrypts anything. It is not secret and is never returned over the
     * channel.
     */
    final String stamp;

    LegacyPinState(LegacyStoreFormat format, int seedCount, String storedPin,
            int failedAttempts, long lockedUntilMillis, String stamp) {
        this(format, seedCount,
                storedPin == null ? Collections.<String>emptyList() : Collections.singletonList(storedPin),
                failedAttempts, lockedUntilMillis, stamp, null);
    }

    static LegacyPinState ofPins(LegacyStoreFormat format, int seedCount, List<String> storedPins,
            int failedAttempts, long lockedUntilMillis, String stamp) {
        return new LegacyPinState(format, seedCount, storedPins, failedAttempts, lockedUntilMillis,
                stamp, null);
    }

    private LegacyPinState(LegacyStoreFormat format, int seedCount, List<String> storedPins,
            int failedAttempts, long lockedUntilMillis, String stamp, Void unused) {
        this.format = format;
        this.seedCount = seedCount;
        this.pinRequired = !storedPins.isEmpty();
        this.storedPin = storedPins.isEmpty() ? null : storedPins.get(0);
        this.storedPins = Collections.unmodifiableList(new ArrayList<>(storedPins));
        this.failedAttempts = failedAttempts;
        this.lockedUntilMillis = lockedUntilMillis;
        this.stamp = stamp;
    }
}
