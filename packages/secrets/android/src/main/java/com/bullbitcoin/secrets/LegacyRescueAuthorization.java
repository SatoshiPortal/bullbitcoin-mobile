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
 * when it is submitted and mints only while it still matches, so a comparison
 * that finishes after a lock can never leave a live grant behind it.
 */
final class LegacyRescueAuthorization {
    private static final int GRANT_BYTES = 16;

    private final SecureRandom random = new SecureRandom();
    /** Guards [grant] and [revocations] together, so mint and revoke cannot interleave. */
    private int revocations;
    private String grant;

    /** The revocation generation a request submitted now belongs to. */
    synchronized int generation() {
        return revocations;
    }

    synchronized boolean isGranted() {
        return grant != null;
    }

    /** Issues a new grant, replacing any previous one. */
    synchronized String mint() {
        return mintLocked();
    }

    /**
     * Issues a grant only if nothing was revoked since [generation].
     *
     * Returns null instead, which is what a queued authorize that outlived its
     * lock must see: a lock is a lifecycle decision, not a race to win.
     */
    synchronized String mintSince(int generation) {
        return generation == revocations ? mintLocked() : null;
    }

    /** Whether [candidate] is the exact live grant of this instance. */
    synchronized boolean accept(String candidate) {
        String current = grant;
        if (current == null || candidate == null) return false;
        return MessageDigest.isEqual(
                current.getBytes(java.nio.charset.StandardCharsets.UTF_8),
                candidate.getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }

    /** Revokes the live grant; every ticket taken before this call is dead. */
    synchronized void revoke() {
        revocations++;
        grant = null;
    }

    private String mintLocked() {
        byte[] bytes = new byte[GRANT_BYTES];
        try {
            random.nextBytes(bytes);
            StringBuilder value = new StringBuilder(GRANT_BYTES * 2);
            for (byte b : bytes) {
                value.append(Character.forDigit((b >> 4) & 0xF, 16));
                value.append(Character.forDigit(b & 0xF, 16));
            }
            grant = value.toString();
            return grant;
        } finally {
            Arrays.fill(bytes, (byte) 0);
        }
    }
}
