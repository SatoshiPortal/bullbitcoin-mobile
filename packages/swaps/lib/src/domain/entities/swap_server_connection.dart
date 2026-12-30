/// What the swap server's live connection reported for one attempt.
enum SwapServerConnection {
  /// A connection attempt was established.
  connected,

  /// A connection attempt failed before it was established.
  connectFailed,

  /// A new connection sequence started, for a new server or an explicit
  /// reset: earlier attempts no longer describe the current connection.
  restarted,
}
