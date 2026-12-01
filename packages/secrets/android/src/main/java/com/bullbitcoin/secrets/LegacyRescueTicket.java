package com.bullbitcoin.secrets;

/**
 * One queued rescue request, with the revocation generation it was submitted in.
 *
 * The ticket is taken on the caller's thread, before the request is queued
 * behind a slow read or a slow comparison. A `lock` or a detach that lands
 * while it waits or runs therefore invalidates it: a comparison can mint no
 * grant, and a preparation must neither read the historical PIN nor adopt its
 * budget. Deciding on completion instead would hand the background the work of
 * a lifecycle decision the engine had already revoked.
 */
final class LegacyRescueTicket {
    private final LegacyRescueAuthorization authorization;
    private final int generation;

    LegacyRescueTicket(LegacyRescueAuthorization authorization) {
        this.authorization = authorization;
        this.generation = authorization.generation();
    }

    /** Whether no lock or detach happened since this request was submitted. */
    boolean live() {
        return authorization.isCurrent(generation);
    }

    /**
     * Runs one bounded persistent change only while this request is still live,
     * under the lock a revocation takes.
     *
     * A {@link #live()} check followed by the write would leave a window: a
     * lock landing between them would still be answered by a write. Returns
     * whether the change ran; false means the request is stale, nothing was
     * written and the caller must not proceed.
     */
    boolean runIfLive(LegacyRescueAuthorization.Admitted change) throws LegacyThrottleException {
        return authorization.runIfCurrent(generation, change);
    }

    /**
     * The grant for this request, bound to [storeStamp], or null when it was
     * revoked meanwhile or no store was authenticated.
     */
    String mint(String storeStamp) {
        return authorization.mintSince(generation, storeStamp);
    }
}
