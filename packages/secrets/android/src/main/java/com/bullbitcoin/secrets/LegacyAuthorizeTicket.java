package com.bullbitcoin.secrets;

/**
 * One authorize request, with the revocation generation it was submitted in.
 *
 * The ticket is taken on the caller's thread, before the request is queued
 * behind a slow read or a slow comparison. A `lock` or a detach that lands
 * while it waits or runs therefore invalidates it, and completion can mint no
 * grant: the alternative — minting on completion — would resurrect a grant the
 * engine had already revoked.
 */
final class LegacyAuthorizeTicket {
    private final LegacyRescueAuthorization authorization;
    private final int generation;

    LegacyAuthorizeTicket(LegacyRescueAuthorization authorization) {
        this.authorization = authorization;
        this.generation = authorization.generation();
    }

    /**
     * The grant for this request, bound to [storeStamp], or null when it was
     * revoked meanwhile or no store was authenticated.
     */
    String mint(String storeStamp) {
        return authorization.mintSince(generation, storeStamp);
    }
}
