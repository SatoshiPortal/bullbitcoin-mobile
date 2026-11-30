package com.bullbitcoin.secrets;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** Only one seed entry per wallet, and a malformed one blocks the read. */
public class LegacySeedWhitelistTest {
    @Test
    public void theHistoricalSeedPrefixIsRecognized() {
        assertTrue(LegacySeedWhitelist.isSeedKey("seed_00112233"));
        assertTrue(LegacySeedWhitelist.isSeedKey("seed_"));
        assertFalse(LegacySeedWhitelist.isSeedKey("securityKey"));
        assertFalse(LegacySeedWhitelist.isSeedKey("failedUnlockAttemptsKey"));
        assertFalse(LegacySeedWhitelist.isSeedKey("unlockLockedUntilKey"));
        assertFalse(LegacySeedWhitelist.isSeedKey(null));
        assertFalse(LegacySeedWhitelist.isSeedKey("wallet_seed_00112233"));
    }

    @Test
    public void onlyAnEightDigitLowercaseFingerprintIsACompleteSeedEntry() {
        assertTrue(LegacySeedWhitelist.isWellFormedSeedKey("seed_00112233"));
        assertTrue(LegacySeedWhitelist.isWellFormedSeedKey("seed_abcdef01"));

        assertFalse(LegacySeedWhitelist.isWellFormedSeedKey("seed_"));
        assertFalse(LegacySeedWhitelist.isWellFormedSeedKey("seed_0011223"));
        assertFalse(LegacySeedWhitelist.isWellFormedSeedKey("seed_001122334"));
        assertFalse(LegacySeedWhitelist.isWellFormedSeedKey("seed_0011223g"));
        assertFalse(LegacySeedWhitelist.isWellFormedSeedKey("seed_ABCDEF01"));
        assertFalse(LegacySeedWhitelist.isWellFormedSeedKey("seed_00112233_2"));
        assertFalse(LegacySeedWhitelist.isWellFormedSeedKey("securityKey"));
        assertFalse(LegacySeedWhitelist.isWellFormedSeedKey(null));
    }
}
