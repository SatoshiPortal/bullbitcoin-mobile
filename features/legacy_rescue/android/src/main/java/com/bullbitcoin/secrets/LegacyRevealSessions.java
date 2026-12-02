package com.bullbitcoin.secrets;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicLong;

/**
 * The preparation handles one engine issued.
 *
 * A handle is the only thing that binds a `reveal` to the store a `prepare`
 * read. The bound stamp lives here, not on the plugin and not on the flow, so
 * two preparations of the same engine coexist: preparing again never overwrites
 * what an earlier preparation read. A handle admits nothing once its session was
 * locked, failed closed, or the engine detached.
 *
 * Handles come from one process-wide sequence, never from a per-engine counter:
 * a detach and a re-attach rebuild this registry, and a handle Dart still holds
 * from the previous attachment must not match a session in the new one.
 *
 * The monitor in this class guards a map lookup and a counter increment only:
 * no keystore read, no throttle write and no seed decryption runs under it, so
 * a lock on the main thread never waits behind the reader's slow work.
 */
final class LegacyRevealSessions {
    /** One preparation: the store it read, and whether it still admits a reveal. */
    static final class Session {
        final long handle;
        final String storeStamp;
        /** Set once the store the preparation read is gone; never cleared. */
        private boolean failed;

        Session(long handle, String storeStamp) {
            this.handle = handle;
            this.storeStamp = storeStamp;
        }
    }

    /**
     * Where a fresh handle comes from.
     *
     * In the app it is the process-wide sequence; a host test injects its own
     * so it can reach the end of the sequence without waiting for it.
     */
    interface Allocator {
        long next();
    }

    /**
     * How many preparations one engine may track at once.
     *
     * Small on purpose: a decoded answer is the only thing that closes a
     * session normally, so this bounds what a response the Dart codec never
     * decodes can accumulate. Beyond it, preparations are refused and existing
     * handles keep working.
     */
    static final int MAX_SESSIONS = 32;

    /** The only source of handles in the app: monotonic for the whole process. */
    private static final AtomicLong PROCESS_HANDLES = new AtomicLong();

    private final Allocator allocator;
    private final Object lock = new Object();
    private final Map<Long, Session> sessions = new HashMap<>();
    /** Set when the sequence is spent; no later call may issue a handle again. */
    private boolean exhausted;
    private boolean revoked;

    LegacyRevealSessions() {
        this(LegacyRevealSessions::nextProcessHandle);
    }

    LegacyRevealSessions(Allocator allocator) {
        this.allocator = allocator;
    }

    /**
     * The next handle of the process.
     *
     * A wrapped sequence is pinned at its end rather than allowed to count back
     * through numbers a session may still hold; the caller then refuses.
     */
    private static long nextProcessHandle() {
        long handle = PROCESS_HANDLES.incrementAndGet();
        if (handle <= 0) {
            // `Long.MAX_VALUE + 1` is negative: the sequence is spent for good.
            PROCESS_HANDLES.set(Long.MAX_VALUE);
        }
        return handle;
    }

    /**
     * Registers a preparation and returns its handle.
     *
     * The engine's attachment and the bound are checked inside the same monitor
     * that inserts the session, so a detach that lands before this call refuses
     * it and one that lands after it removes it: no handle outlives the detach
     * that raced it. Exhaustion, a duplicate and a full registry all fail
     * closed; a handle is never reissued.
     */
    long open(String storeStamp) throws LegacyReadException {
        if (storeStamp == null) throw new LegacyReadException("inconsistent");
        synchronized (lock) {
            if (revoked || exhausted) throw new LegacyReadException("denied");
            if (sessions.size() >= MAX_SESSIONS) throw new LegacyReadException("denied");
            long handle = allocator.next();
            if (handle <= 0) {
                // A negative or wrapped number would collide with a handle a
                // reveal may still hold. Refuse for the rest of this engine.
                exhausted = true;
                throw new LegacyReadException("denied");
            }
            if (sessions.put(handle, new Session(handle, storeStamp)) != null) {
                sessions.remove(handle);
                exhausted = true;
                throw new LegacyReadException("denied");
            }
            return handle;
        }
    }

    /** Whether a preparation would be registered, asked before the store is read. */
    boolean admitsNewSession() {
        synchronized (lock) {
            return !revoked && !exhausted && sessions.size() < MAX_SESSIONS;
        }
    }

    /**
     * The session a reveal may proceed under.
     *
     * An unknown, locked, failed-closed or detached handle is a denial, so a
     * reveal never reaches the store, the throttle or a seed on its word.
     */
    Session admit(long handle) throws LegacyReadException {
        synchronized (lock) {
            Session session = sessions.get(handle);
            if (session == null || session.failed) throw new LegacyReadException("denied");
            return session;
        }
    }

    /** Whether the session still admits work, asked again before each effect. */
    boolean isOpen(long handle) {
        synchronized (lock) {
            Session session = sessions.get(handle);
            return session != null && !session.failed;
        }
    }

    /**
     * Whether a successful answer produced under [handle] may be delivered.
     *
     * Only an OPEN session delivers. A FAILED session has already refused its
     * store (that refusal travels as an error, never through this gate), and a
     * closed or revoked one has nothing left to say: a seed answer queued
     * before the failure must not be handed over after it.
     */
    boolean deliverable(long handle) {
        return isOpen(handle);
    }

    /**
     * Fails a session closed after its store was replaced.
     *
     * The session keeps no authority of its own to rebuild: only a new
     * preparation, with a new handle, can bind another store.
     */
    void fail(long handle) {
        synchronized (lock) {
            Session session = sessions.get(handle);
            if (session != null) session.failed = true;
        }
    }

    /**
     * Ends exactly one session.
     *
     * An unknown or already-closed handle is a denial, never a wider
     * revocation: a stale lock cannot silence another session's reveal.
     */
    void close(long handle) throws LegacyReadException {
        synchronized (lock) {
            if (sessions.remove(handle) == null) throw new LegacyReadException("denied");
        }
    }

    /** Ends every session of this engine: nothing it issued survives a detach. */
    void revokeAll() {
        synchronized (lock) {
            revoked = true;
            sessions.clear();
        }
    }

    /** Whether this engine still admits work at all. */
    LegacyRevealFlow.Admission admission() {
        return () -> {
            synchronized (lock) {
                return !revoked;
            }
        };
    }

    /** The open sessions, for the host tests that pin this contract. */
    int size() {
        synchronized (lock) {
            return sessions.size();
        }
    }
}
