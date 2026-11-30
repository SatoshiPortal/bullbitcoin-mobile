package com.bullbitcoin.secrets;

import java.util.Map;

/**
 * Runs one seed read and delivers it only while the grant that asked for it is
 * still the live one.
 *
 * The reader is slow enough — a Keystore unwrap and one AEAD operation per
 * seed — that a lock, a second engine or a replaced grant can land while it
 * runs. Checking before the read alone would hand back material the engine has
 * already revoked, so the grant is checked again afterwards, on the same
 * thread, immediately before the values are returned.
 *
 * The guard owns no state and mints nothing: the grant, and the rule that one
 * engine's grant is nobody else's, stay in {@link LegacyRescueAuthorization}.
 */
final class LegacyRescueReadGuard {
    /** The slow part, kept behind an interface so a test can interleave a revocation. */
    interface Read {
        Map<String, String> read() throws LegacyReadException;
    }

    private final LegacyRescueAuthorization authorization;

    LegacyRescueReadGuard(LegacyRescueAuthorization authorization) {
        this.authorization = authorization;
    }

    /**
     * The seeds, or {@link LegacyRescueDeniedException} when the grant was
     * missing, foreign, replaced or revoked at either check.
     */
    Map<String, String> read(String grant, Read read)
            throws LegacyReadException, LegacyRescueDeniedException {
        if (!authorization.accept(grant)) throw new LegacyRescueDeniedException();
        Map<String, String> seeds = read.read();
        // A revocation during the read must not deliver what it revoked.
        if (!authorization.accept(grant)) throw new LegacyRescueDeniedException();
        return seeds;
    }
}
