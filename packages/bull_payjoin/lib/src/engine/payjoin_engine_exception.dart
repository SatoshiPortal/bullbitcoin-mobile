class PayjoinEngineException implements Exception {
  final String message;

  const PayjoinEngineException(this.message);

  @override
  String toString() => message;
}

/// A sender start that failed after its session was persisted: the
/// directory post did not go through, the row keeps the signed original and
/// its poll and fallback watcher are armed. Distinct from every other start
/// failure so a caller can tell "my post failed, the session is mine" from a
/// rejection on behalf of another live session for the same payment.
class PayjoinSenderKeptException extends PayjoinEngineException {
  final String originalTxId;
  final Object cause;
  final bool publicationUnknown;

  PayjoinSenderKeptException(
    this.originalTxId,
    this.cause, {
    this.publicationUnknown = false,
  }) : super('Sender retained after directory publication failed');
}

/// Refuses one operation whose network has no usable transport: a regtest
/// build without its pinned trust, or one whose pin no longer matches. Only
/// the refused network's operation fails; the same store keeps serving the
/// other networks.
final class PayjoinNetworkUnavailableException implements Exception {
  final String message;

  const PayjoinNetworkUnavailableException(this.message);

  @override
  String toString() => message;
}
