/// What the swap server's live connection reported.
enum SwapServerConnection {
  /// A connection attempt was established.
  connected,

  /// A connection attempt failed before it was established.
  connectFailed,

  /// An established connection closed.
  closed,

  /// A new connection sequence started, for a new server or an explicit
  /// reset: earlier attempts no longer describe the current connection.
  restarted,
}

/// One [SwapServerConnection] report and when it happened, so a listener that
/// joins late can still tell a fresh failure streak from an old one.
final class SwapServerConnectionEvent {
  final SwapServerConnection kind;
  final DateTime at;

  const SwapServerConnectionEvent(this.kind, this.at);

  @override
  bool operator ==(Object other) =>
      other is SwapServerConnectionEvent &&
      other.kind == kind &&
      other.at == at;

  @override
  int get hashCode => Object.hash(kind, at);

  @override
  String toString() => 'SwapServerConnectionEvent($kind, $at)';
}
