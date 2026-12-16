/// Only [SilentSendLinkAvailability.absent] permits a Bitcoin fallback.
/// Errors and unfinished local reads are returned separately as a failure.
enum SilentSendLinkAvailability { available, absent, revoked }

/// Ordinary config reads invalidate a snapshot, not the delivery itself.
/// A wallet revocation invalidates even a delivery waiting for those reads.
enum SilentSendLinkChange { configuration, revocation }
