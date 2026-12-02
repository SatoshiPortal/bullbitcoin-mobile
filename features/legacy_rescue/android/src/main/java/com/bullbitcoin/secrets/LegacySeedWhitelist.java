package com.bullbitcoin.secrets;

import java.util.regex.Pattern;

/**
 * The only stored keys the rescue may hand back: one seed per wallet.
 *
 * The historical seed datasource composed `seed_<fingerprint>` keys; the PIN,
 * the attempt counter, the lockout deadline and every other legacy entry stay
 * inside the plugin. A `seed_` key whose suffix is not an 8-digit lowercase
 * fingerprint is refused rather than skipped: a partial inventory would let a
 * caller claim a complete backup.
 */
final class LegacySeedWhitelist {
    static final String PREFIX = "seed_";
    private static final Pattern SEED_KEY = Pattern.compile("^seed_[0-9a-f]{8}$");

    private LegacySeedWhitelist() {}

    /** Whether a decoded preference name is a seed entry. */
    static boolean isSeedKey(String name) {
        return name != null && name.startsWith(PREFIX);
    }

    /**
     * Whether a decoded preference name is a well-formed seed entry. Any
     * `seed_` key must satisfy this, or the read fails closed.
     */
    static boolean isWellFormedSeedKey(String name) {
        return name != null && SEED_KEY.matcher(name).matches();
    }
}
