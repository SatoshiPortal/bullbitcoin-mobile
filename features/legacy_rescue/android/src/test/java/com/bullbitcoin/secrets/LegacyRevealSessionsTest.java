package com.bullbitcoin.secrets;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

/**
 * The handles one engine issues, as the channel uses them.
 *
 * A handle is the only thing that binds a reveal to the store a preparation
 * read, so these tests pin the parts a reveal depends on: distinct handles that
 * are never reused, a lock that ends exactly one session, a session that failed
 * closed and admits nothing, and a detach that ends them all.
 */
public class LegacyRevealSessionsTest {
    @Test
    public void handlesArePositiveDistinctAndNeverReused() throws Exception {
        LegacyRevealSessions sessions = new LegacyRevealSessions();

        long first = sessions.open("store-a");
        long second = sessions.open("store-b");
        long third = sessions.open("store-c");

        assertTrue(first > 0);
        assertNotEquals(first, second);
        assertNotEquals(second, third);

        // A closed handle is never issued again: a reveal still holding it must
        // not be bound to a later session.
        sessions.close(second);
        long fourth = sessions.open("store-d");
        assertTrue(fourth > third);
        assertNotEquals(second, fourth);
    }

    @Test
    public void anUnknownHandleIsDeniedForBothRevealAndLock() throws Exception {
        LegacyRevealSessions sessions = new LegacyRevealSessions();
        sessions.open("store-a");

        try {
            sessions.admit(99);
            fail("an unknown handle must not admit a reveal");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        try {
            sessions.close(99);
            fail("an unknown handle must not be locked");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertFalse(sessions.isOpen(99));
        assertFalse(sessions.deliverable(99));
        // Neither call touched the one session that exists.
        assertEquals(1, sessions.size());
    }

    @Test
    public void aFailedSessionAdmitsNoRevealAndDeliversNoSuccessButIsStillLockable() throws Exception {
        LegacyRevealSessions sessions = new LegacyRevealSessions();
        long handle = sessions.open("store-a");

        sessions.fail(handle);

        // Failed closed: another reveal through it is denied...
        try {
            sessions.admit(handle);
            fail("a failed session must not admit a reveal");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertFalse(sessions.isOpen(handle));
        // ...and a successful answer produced before the failure must not be
        // delivered afterwards. The `changed` refusal that failed the session
        // travels as an error, never through this gate.
        assertFalse("a failed session must not deliver a successful answer",
                sessions.deliverable(handle));
        // Its own lock still works, and the second one is a denial.
        sessions.close(handle);
        assertEquals(0, sessions.size());
    }

    @Test
    public void handlesAreProcessWideAndNeverReusedAcrossRegistries() throws Exception {
        // A detach and a re-attach build a new registry. A handle issued by the
        // previous one must never match a session in the new one.
        LegacyRevealSessions first = new LegacyRevealSessions();
        LegacyRevealSessions second = new LegacyRevealSessions();
        long old = first.open("store-a");
        long fresh = second.open("store-b");

        assertNotEquals(old, fresh);
        assertTrue(fresh > old);
        try {
            first.admit(fresh);
            fail("an old engine must not adopt a newer handle");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        try {
            second.admit(old);
            fail("a stale handle must not match a newer registry");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        // A lock, too: a stale handle must not end a session of the new engine.
        try {
            second.close(old);
            fail("a stale handle must not lock a session of the new engine");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertFalse(second.deliverable(old));
        assertEquals(1, first.size());
        assertEquals(1, second.size());
    }

    @Test
    public void anExhaustedHandleSequenceFailsClosedAndNeverReissues() throws Exception {
        // The end of the sequence is reachable in principle; when it is, no
        // negative or wrapped number may become a handle, and no later attempt
        // may start reusing old ones.
        LegacyRevealSessions.Allocator end = new LegacyRevealSessions.Allocator() {
            long next = Long.MAX_VALUE - 1;

            @Override
            public long next() {
                return next++;
            }
        };
        LegacyRevealSessions sessions = new LegacyRevealSessions(end);

        long first = sessions.open("store-a");
        long second = sessions.open("store-b");
        assertTrue(first > 0);
        assertTrue(second > first);

        for (int attempt = 0; attempt < 4; attempt++) {
            try {
                sessions.open("store-c");
                fail("an exhausted sequence must not issue a handle");
            } catch (LegacyReadException e) {
                assertEquals("denied", e.code);
            }
        }
        assertEquals(2, sessions.size());
        assertEquals(first, sessions.admit(first).handle);
    }

    @Test
    public void simultaneousPreparationsAreBounded() throws Exception {
        LegacyRevealSessions sessions = new LegacyRevealSessions();
        long first = sessions.open("store-0");
        for (int i = 1; i < LegacyRevealSessions.MAX_SESSIONS; i++) {
            sessions.open("store-" + i);
        }
        assertEquals(LegacyRevealSessions.MAX_SESSIONS, sessions.size());

        try {
            sessions.open("store-refused");
            fail("a registry at its maximum must not track another session");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        // The bound held, and the handle that already existed still admits.
        assertEquals(LegacyRevealSessions.MAX_SESSIONS, sessions.size());
        assertEquals("store-0", sessions.admit(first).storeStamp);

        // Closing one frees exactly one slot; the new handle is fresh.
        sessions.close(first);
        long replacement = sessions.open("store-replacement");
        assertTrue(replacement > first);
        assertEquals(LegacyRevealSessions.MAX_SESSIONS, sessions.size());
    }

    @Test
    public void closingOneSessionLeavesTheOthersOpen() throws Exception {
        LegacyRevealSessions sessions = new LegacyRevealSessions();
        long first = sessions.open("store-a");
        long second = sessions.open("store-b");

        sessions.close(first);

        assertEquals(1, sessions.size());
        assertEquals("store-b", sessions.admit(second).storeStamp);
        // The lock is idempotent for the session's state: a repeat is denied
        // and revokes nothing else.
        try {
            sessions.close(first);
            fail("a stale lock must be denied");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        assertEquals(1, sessions.size());
        assertEquals("store-b", sessions.admit(second).storeStamp);
    }

    @Test
    public void aDetachedEngineIssuesNothingAndAdmitsNothing() throws Exception {
        LegacyRevealSessions sessions = new LegacyRevealSessions();
        long handle = sessions.open("store-a");

        sessions.revokeAll();

        assertFalse(sessions.admission().isCurrent());
        assertFalse(sessions.isOpen(handle));
        assertFalse(sessions.deliverable(handle));
        assertEquals(0, sessions.size());
        try {
            sessions.admit(handle);
            fail("a detached engine must not admit a reveal");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
        try {
            sessions.open("store-b");
            fail("a detached engine must not issue a handle");
        } catch (LegacyReadException e) {
            assertEquals("denied", e.code);
        }
    }
}
