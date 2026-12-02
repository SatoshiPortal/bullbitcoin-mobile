package com.bullbitcoin.secrets;

import java.util.regex.Pattern;

/**
 * The only stored keys the rescue may hand back: one record per wallet.
 *
 * Three historical shapes held a recovery phrase: `seed_<fingerprint>` from
 * 5.0.0 on, a bare `<fingerprint>` from 0.1.9 to 0.4.4, and the wallet record
 * `<fingerprint>_<type>` (prefixed `tn::` on testnet) before that. The PIN, the
 * attempt counter, the lockout deadline and every other entry stay inside the
 * plugin. A `seed_` key that fits none of them is refused rather than skipped:
 * a partial inventory would let a caller claim a complete backup.
 */
final class LegacySeedWhitelist {
    static final String PREFIX = "seed_";
    private static final String BACKUP_SUFFIX = "_BACKUP";
    private static final Pattern SEED_KEY = Pattern.compile("^seed_[0-9a-f]{8}$");
    private static final Pattern FINGERPRINT_KEY = Pattern.compile("^[0-9a-fA-F]{8}$");
    private static final Pattern WALLET_KEY =
            Pattern.compile("^(tn::)?[0-9a-fA-F]{8}_[A-Za-z0-9]+$");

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

    /**
     * The name a wallet record is reported under, or null for any other entry.
     *
     * A `_BACKUP` copy set aside by the current plugin's migration resolves to
     * the entry it copies.
     */
    static String seedName(String name) throws LegacyReadException {
        if (name == null) return null;
        String base = name.endsWith(BACKUP_SUFFIX)
                ? name.substring(0, name.length() - BACKUP_SUFFIX.length())
                : name;
        if (isSeedKey(base)) {
            if (!isWellFormedSeedKey(base)) throw new LegacyReadException("unreadable");
            return base;
        }
        if (FINGERPRINT_KEY.matcher(base).matches()) return base;
        if (WALLET_KEY.matcher(name).matches()) return name;
        return WALLET_KEY.matcher(base).matches() ? base : null;
    }
}
