package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.Test;

/**
 * The read guard: a slow read must not deliver what a lock, a detach or a
 * second engine revoked while it ran.
 *
 * The read is a real blocking supplier here, so the revocation is interleaved
 * on another thread exactly as `lock` arrives on the method-call thread.
 */
public class LegacyRescueReadGuardTest {
    private static final String STAMP = "synthetic-store-stamp";
    private static final Map<String, String> SEEDS = Map.of("seed_00112233", "synthetic");

    /** A fresh inventory for one read; the guard hands back exactly what it read. */
    private static LegacyKeystoreReader.SeedInventory seeds() {
        LegacyKeystoreReader.SeedInventory inventory = new LegacyKeystoreReader.SeedInventory();
        inventory.seeds.putAll(SEEDS);
        return inventory;
    }

    @Test
    public void aRevocationDuringTheReadWithholdsTheSeeds() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        String grant = authorization.mint(STAMP);
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        AtomicBoolean delivered = new AtomicBoolean(false);

        Thread reader = new Thread(() -> {
            try {
                LegacyKeystoreReader.SeedInventory seeds = guard.read(grant, storedStamp -> {
                    entered.countDown();
                    try {
                        release.await(10, TimeUnit.SECONDS);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                    }
                    return seeds();
                });
                delivered.set(!seeds.isEmpty());
            } catch (LegacyRescueDeniedException expected) {
                // The grant was revoked while the read was in flight.
            } catch (Exception e) {
                fail("unexpected " + e);
            }
        });
        reader.start();
        assertTrue(entered.await(10, TimeUnit.SECONDS));
        authorization.revoke();
        release.countDown();
        reader.join(10_000);

        assertEquals(false, delivered.get());
    }

    @Test
    public void aGrantReplacedDuringTheReadIsAlsoDenied() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        String grant = authorization.mint(STAMP);
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);

        // The read itself mints the next grant, as an engine that locked and
        // authorized again would.
        expectDenied(guard, grant, storedStamp -> {
            authorization.mint(STAMP);
            return seeds();
        });

        // The replacement is the live one, and the old value is dead.
        assertEquals(false, authorization.accept(grant));
    }

    @Test
    public void aForgedOrMissingGrantNeverRunsTheRead() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        authorization.mint(STAMP);
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        AtomicBoolean ran = new AtomicBoolean(false);

        for (String candidate : new String[] {null, "", "forged"}) {
            expectDenied(guard, candidate, storedStamp -> {
                ran.set(true);
                return seeds();
            });
        }

        // Another engine's grant is foreign to this one.
        String foreign = new LegacyRescueAuthorization().mint(STAMP);
        expectDenied(guard, foreign, storedStamp -> {
            ran.set(true);
            return seeds();
        });
        assertEquals(false, ran.get());
    }

    @Test
    public void theReadIsAskedAgainstTheStoreStampOfItsGrant() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        AtomicReference<String> seen = new AtomicReference<>();

        // The read can only compare the store the PIN was accepted against.
        assertEquals(SEEDS, guard.read(authorization.mint("store-one"), stamp -> {
            seen.set(stamp);
            return seeds();
        }).seeds);
        assertEquals("store-one", seen.get());
    }

    @Test
    public void anAcceptedReadIsDeliveredOnce() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        assertEquals(SEEDS, guard.read(authorization.mint(STAMP), stamp -> seeds()).seeds);
    }

    @Test
    public void aReadThatCompletedBeforeARevocationIsNotDeliverable() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        String grant = authorization.mint(STAMP);

        assertEquals(SEEDS, guard.read(grant, stamp -> seeds()).seeds);
        // The reader has answered; the main thread has not delivered yet.
        assertTrue(guard.deliverable(grant));

        authorization.revoke();

        // A lock or a detach that lands before the queued success wins.
        assertFalse(guard.deliverable(grant));
        // A replacement grant does not revive the old one.
        String replacement = authorization.mint(STAMP);
        assertFalse(guard.deliverable(grant));
        assertTrue(guard.deliverable(replacement));
    }

    @Test
    public void aFailingReadKeepsItsOwnCode() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        String grant = authorization.mint(STAMP);
        try {
            guard.read(grant, stamp -> {
                throw new LegacyReadException("unreadable");
            });
            fail("the read's own failure must not be swallowed");
        } catch (LegacyReadException e) {
            assertEquals("unreadable", e.code);
        }
    }

    private static void expectDenied(LegacyRescueReadGuard guard, String grant,
            LegacyRescueReadGuard.Read read) throws Exception {
        try {
            guard.read(grant, read);
            fail("a read without the live grant must be denied");
        } catch (LegacyRescueDeniedException expected) {
            assertEquals("denied", expected.getMessage());
        }
    }
}
