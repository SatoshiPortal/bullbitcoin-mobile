package com.bullbitcoin.secrets;

/**
 * Runs one seed read and delivers it only while the grant that asked for it is
 * still the live one.
 *
 * The reader is slow enough — a Keystore unwrap and one AEAD operation per
 * seed — that a lock, a second engine or a replaced grant can land while it
 * runs. Checking before the read alone would hand back material the engine has
 * already revoked, so the grant is checked again afterwards, on the same
 * thread, immediately before the values are returned. The answer is then
 * posted to the main thread, where a `lock` can run ahead of it, so
 * {@link #deliverable} asks the same question there immediately before
 * `result.success`.
 *
 * The guard owns no state and mints nothing: the grant, the store stamp it is
 * bound to, and the rule that one engine's grant is nobody else's, stay in
 * {@link LegacyRescueAuthorization}.
 */
final class LegacyRescueReadGuard {
    /** The slow part, kept behind an interface so a test can interleave a revocation. */
    interface Read {
        LegacyKeystoreReader.SeedInventory read(String storedStamp)
                throws LegacyReadException;
    }

    private final LegacyRescueAuthorization authorization;

    LegacyRescueReadGuard(LegacyRescueAuthorization authorization) {
        this.authorization = authorization;
    }

    /**
     * The seeds, or {@link LegacyRescueDeniedException} when the grant was
     * missing, foreign, replaced or revoked at either check.
     *
     * The read is handed the store stamp bound to the live grant, so it can
     * re-read the files and refuse a replacement before decrypting.
     */
    LegacyKeystoreReader.SeedInventory read(String grant, Read read)
            throws LegacyReadException, LegacyRescueDeniedException {
        String storedStamp = authorization.stampOf(grant);
        if (storedStamp == null) throw new LegacyRescueDeniedException();
        LegacyKeystoreReader.SeedInventory inventory = read.read(storedStamp);
        // A revocation during the read must not deliver what it revoked.
        if (!authorization.accept(grant)) throw new LegacyRescueDeniedException();
        return inventory;
    }

    /**
     * The final delivery decision, taken on the thread that answers the call.
     *
     * {@link #read} re-checks after its slow part, but the answer is posted to
     * the main thread and a `lock` or a detach can run there in between.
     * Asking again immediately before `result.success` makes that ordering
     * final: a revocation that happened is never followed by a delivery.
     */
    boolean deliverable(String grant) {
        return authorization.accept(grant);
    }
}
