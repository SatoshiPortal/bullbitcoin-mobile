package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.Test;

/**
 * The read guard: a slow read must not deliver what a lock, a detach or a
 * second engine revoked while it ran.
 *
 * The read is a real blocking supplier here, so the revocation is interleaved
 * on another thread exactly as `lock` arrives on the method-call thread.
 */
public class LegacyRescueReadGuardTest {
    private static final Map<String, String> SEEDS = Map.of("seed_00112233", "synthetic");

    @Test
    public void aRevocationDuringTheReadWithholdsTheSeeds() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        String grant = authorization.mint();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        CountDownLatch entered = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        AtomicBoolean delivered = new AtomicBoolean(false);

        Thread reader = new Thread(() -> {
            try {
                Map<String, String> seeds = guard.read(grant, () -> {
                    entered.countDown();
                    try {
                        release.await(10, TimeUnit.SECONDS);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                    }
                    return SEEDS;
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
        String grant = authorization.mint();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);

        // The read itself mints the next grant, as an engine that locked and
        // authorized again would.
        expectDenied(guard, grant, () -> {
            authorization.mint();
            return SEEDS;
        });

        // The replacement is the live one, and the old value is dead.
        assertEquals(false, authorization.accept(grant));
    }

    @Test
    public void aForgedOrMissingGrantNeverRunsTheRead() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        authorization.mint();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        AtomicBoolean ran = new AtomicBoolean(false);

        for (String candidate : new String[] {null, "", "forged"}) {
            expectDenied(guard, candidate, () -> {
                ran.set(true);
                return SEEDS;
            });
        }

        // Another engine's grant is foreign to this one.
        String foreign = new LegacyRescueAuthorization().mint();
        expectDenied(guard, foreign, () -> {
            ran.set(true);
            return SEEDS;
        });
        assertEquals(false, ran.get());
    }

    @Test
    public void anAcceptedReadIsDeliveredOnce() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        assertEquals(SEEDS, guard.read(authorization.mint(), () -> SEEDS));
    }

    @Test
    public void aFailingReadKeepsItsOwnCode() throws Exception {
        LegacyRescueAuthorization authorization = new LegacyRescueAuthorization();
        LegacyRescueReadGuard guard = new LegacyRescueReadGuard(authorization);
        String grant = authorization.mint();
        try {
            guard.read(grant, () -> {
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
