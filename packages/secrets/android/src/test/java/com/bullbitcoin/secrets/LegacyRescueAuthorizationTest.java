package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** Authorization is this instance's grant, and nothing else. */
public class LegacyRescueAuthorizationTest {
    private static final String STAMP = "synthetic-store-stamp";

    @Test
    public void aGrantIsFreshUnguessableHexAndOnlyAcceptedByItsOwner() {
        LegacyRescueAuthorization first = new LegacyRescueAuthorization();
        LegacyRescueAuthorization second = new LegacyRescueAuthorization();

        String grant = first.mint(STAMP);

        assertEquals(32, grant.length());
        assertTrue(grant.matches("[0-9a-f]{32}"));
        assertTrue(first.accept(grant));
        // A second engine has its own grant state; it cannot replay the first.
        assertFalse(second.accept(grant));
        assertFalse(first.accept("0".repeat(32)));
        assertFalse(first.accept(grant.substring(0, 31)));
        assertFalse(first.accept(grant + "0"));
        assertFalse(first.accept(null));
        assertFalse(first.accept(""));

        // Minting replaces the previous grant rather than adding one.
        assertFalse(grant.equals(first.mint(STAMP)));
        assertFalse(first.accept(grant));
    }

    @Test
    public void aGrantCarriesTheStoreStampItWasMintedAgainst() {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        String first = authorization.mint("store-one");

        assertEquals("store-one", authorization.stampOf(first));

        String second = authorization.mint("store-two");
        // The replacement is the live one, and the old stamp is gone with it.
        assertNull(authorization.stampOf(first));
        assertEquals("store-two", authorization.stampOf(second));
        assertNull(authorization.stampOf("forged"));
        assertNull(authorization.stampOf(null));

        authorization.revoke();
        assertNull(authorization.stampOf(second));
    }

    @Test
    public void noGrantIsMintedWithoutAStoreToBindItTo() {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();

        assertNull(authorization.mint(null));
        assertNull(authorization.mint(""));
        assertFalse(authorization.isGranted());
    }

    @Test
    public void revokingDropsTheGrantForGood() {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        String grant = authorization.mint(STAMP);

        authorization.revoke();

        assertFalse(authorization.isGranted());
        assertFalse(authorization.accept(grant));
        assertNull(authorization.stampOf(grant));
        // A revoked instance may be granted again, with a new value.
        String next = authorization.mint(STAMP);
        assertNotNull(next);
        assertFalse(grant.equals(next));
        assertTrue(authorization.accept(next));
    }

    @Test
    public void anInstanceStartsWithNoGrant() {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        assertFalse(authorization.isGranted());
        assertFalse(authorization.accept(null));
        assertNull(authorization.stampOf(null));
    }

    @Test
    public void aTicketFromBeforeARevocationCannotMint() {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        assertTrue(authorization.accept(authorization.mint(STAMP)));

        // Submitted before the lock, completing after it: no grant, and the
        // pre-lock grant is not resurrected either.
        LegacyAuthorizeTicket stale = new LegacyAuthorizeTicket(authorization);
        authorization.revoke();
        assertNull(stale.mint(STAMP));
        assertFalse(authorization.isGranted());

        // A request submitted after the lock mints normally.
        LegacyAuthorizeTicket fresh = new LegacyAuthorizeTicket(authorization);
        String granted = fresh.mint(STAMP);
        assertNotNull(granted);
        assertTrue(authorization.accept(granted));
        // And the stale ticket stays dead.
        assertNull(stale.mint(STAMP));
        assertTrue(authorization.accept(granted));
    }

    @Test
    public void everyRevocationAdvancesTheTicketGeneration() {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyAuthorizeTicket first = new LegacyAuthorizeTicket(authorization);
        authorization.revoke();
        LegacyAuthorizeTicket second = new LegacyAuthorizeTicket(authorization);
        authorization.revoke();

        assertNull(first.mint(STAMP));
        assertNull(second.mint(STAMP));
        assertFalse(authorization.isGranted());
        assertNotNull(new LegacyAuthorizeTicket(authorization).mint(STAMP));
    }
}
