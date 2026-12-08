class PayjoinEngineException implements Exception {
  final String message;

  const PayjoinEngineException(this.message);

  @override
  String toString() => message;
}

final class PayjoinSessionConflictException extends PayjoinEngineException {
  final String id;

  const PayjoinSessionConflictException(this.id)
    : super('A Payjoin session already exists for this payment');
}

/// A sender start that failed after its session was persisted.
/// The row keeps the signed original; its poll and fallback watcher can drive it if the row is readable.
/// This distinguishes a retained original from a conflict with another live session for the same payment.
class PayjoinSenderKeptException extends PayjoinEngineException {
  final String originalTxId;
  final Object cause;
  final String sessionRef;
  final bool publicationUnknown;

  PayjoinSenderKeptException(
    this.originalTxId,
    this.cause, {
    required this.sessionRef,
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
