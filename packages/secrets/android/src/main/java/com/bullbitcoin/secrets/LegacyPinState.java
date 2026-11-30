package com.bullbitcoin.secrets;

/**
 * The stored PIN, which must never leave this package or be retained.
 *
 * Only the plugin's `authorize` handler reads {@link #storedPin}, compares it
 * and lets the reference go. It is never returned over the channel, never
 * logged and never cached on the plugin.
 */
final class LegacyPinState {
    final LegacyStoreFormat format;
    final int seedCount;
    final boolean pinRequired;
    final String storedPin;
    final int failedAttempts;
    final long lockedUntilMillis;
    /**
     * The digest of the store these values were read from.
     *
     * A grant minted from this state is bound to it, and a later read must find
     * the same bytes before it decrypts anything. It is not secret and is never
     * returned over the channel.
     */
    final String stamp;

    LegacyPinState(LegacyStoreFormat format, int seedCount, String storedPin,
            int failedAttempts, long lockedUntilMillis, String stamp) {
        this.format = format;
        this.seedCount = seedCount;
        this.pinRequired = storedPin != null;
        this.storedPin = storedPin;
        this.failedAttempts = failedAttempts;
        this.lockedUntilMillis = lockedUntilMillis;
        this.stamp = stamp;
    }
}
