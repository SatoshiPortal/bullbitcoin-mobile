package com.bullbitcoin.secrets;

import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Arrays;

/**
 * One engine's proof that the historical PIN was accepted.
 *
 * The grant exists only in this object: it is never written to disk, never
 * survives a detach or a lock, and is never shared with another plugin
 * instance. A background engine therefore cannot replay what the foreground
 * engine obtained, and a forged or replayed value is rejected here.
 *
 * Every revocation increments a generation. A request captures that generation
 * when it is submitted and mints, or writes its persistent budget, only while
 * it still matches, so a comparison that finishes after a lock can never leave
 * a live grant behind it and a preparation cannot adopt a budget the engine has
 * already given up on.
 *
 * A grant also carries the stamp of the store its PIN state was authenticated
 * against. A read presenting the grant learns that stamp and must find the same
 * bytes before it decrypts a value, so a store replaced after authorization is
 * refused even when it holds the same number of seeds. The stamp is derived
 * from ciphertext, is never secret and never crosses the channel.
 */
final class LegacyRescueAuthorization {
    private static final int GRANT_BYTES = 16;

    /**
     * What one request runs while it is still admitted: a single bounded
     * persistent change, after the slow part it depended on has completed.
     */
    interface Admitted {
        void run() throws LegacyThrottleException;
    }

    private final SecureRandom random = new SecureRandom();
    /**
     * Guards [grant], [stamp], [revocations] and an admitted change together,
     * so mint, admit and revoke cannot interleave.
     */
    private int revocations;
    private String grant;
    private String stamp;

    /** The revocation generation a request submitted now belongs to. */
    synchronized int generation() {
        return revocations;
    }

    /** Whether nothing was revoked since [generation] was captured. */
    synchronized boolean isCurrent(int generation) {
        return generation == revocations;
    }

    synchronized boolean isGranted() {
        return grant != null;
    }

    /** Issues a store-bound grant, replacing any previous one. */
    synchronized String mint(String storeStamp) {
        return mintLocked(storeStamp);
    }

    /**
     * Issues a store-bound grant only if nothing was revoked since [generation].
     *
     * Returns null instead, which is what a queued authorize that outlived its
     * lock must see: a lock is a lifecycle decision, not a race to win.
     */
    synchronized String mintSince(int generation, String storeStamp) {
        return generation == revocations ? mintLocked(storeStamp) : null;
    }

    /** Whether [candidate] is the exact live grant of this instance. */
    synchronized boolean accept(String candidate) {
        return matchesLocked(candidate);
    }

    /**
     * The store stamp bound to [candidate], or null when it is not the live
     * grant of this instance.
     *
     * A read that gets a stamp may decrypt against it; a read that gets null
     * must not run at all.
     */
    synchronized String stampOf(String candidate) {
        return matchesLocked(candidate) ? stamp : null;
    }

    /** Revokes the live grant; every ticket taken before this call is dead. */
    synchronized void revoke() {
        revocations++;
        grant = null;
        stamp = null;
    }

    /**
     * Runs [change] only while [generation] is current, holding the lock
     * {@link #revoke()} takes.
     *
     * A revocation therefore lands entirely before the change (it does not run)
     * or entirely after it (the change stands and is accounted for), never
     * between the check that permits a persistent write and the write itself.
     * Returns whether the change ran.
     */
    synchronized boolean runIfCurrent(int generation, Admitted change)
            throws LegacyThrottleException {
        if (generation != revocations) return false;
        change.run();
        return true;
    }

    private boolean matchesLocked(String candidate) {
        String current = grant;
        if (current == null || candidate == null) return false;
        return MessageDigest.isEqual(
                current.getBytes(java.nio.charset.StandardCharsets.UTF_8),
                candidate.getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }

    private String mintLocked(String storeStamp) {
        // No store, no grant: an authorization always names what it opened.
        if (storeStamp == null || storeStamp.isEmpty()) return null;
        byte[] bytes = new byte[GRANT_BYTES];
        try {
            random.nextBytes(bytes);
            StringBuilder value = new StringBuilder(GRANT_BYTES * 2);
            for (byte b : bytes) {
                value.append(Character.forDigit((b >> 4) & 0xF, 16));
                value.append(Character.forDigit(b & 0xF, 16));
            }
            grant = value.toString();
            stamp = storeStamp;
            return grant;
        } finally {
            Arrays.fill(bytes, (byte) 0);
        }
    }
}
