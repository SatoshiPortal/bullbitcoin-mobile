import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart';

/// The persisted Payjoin sender session a payment may adopt after its start failed, looked up by payment request on the paying wallet's network.
///
/// The engine persists the session — signed original included — before posting to the directory, and a post failure deliberately keeps the row so the expiry fallback can settle the payment.
/// A session watch alone cannot tell the caller whether there is a row to adopt.
///
/// Only a session that is this payment's is adoptable: an ongoing sender
/// session for the same wallet and amount. A terminal row (completed,
/// aborted or expired) is never replayed by the session stream and would
/// strand the flow; a live row for another wallet or amount belongs to an
/// earlier payment on the same link and would report this amount as sent.
class GetAdoptablePayjoinSenderUsecase {
  final PayjoinSessions _sessions;

  const GetAdoptablePayjoinSenderUsecase(this._sessions);

  /// A retained start can require its persisted original transaction identity.
  /// A storage read failure also returns null.
  /// An absent or unreadable row is not proof that an original with unknown publication was never sent.
  Future<PayjoinSenderSession?> execute({
    required BitcoinNetwork network,
    required String requestUri,
    required String walletId,
    required int? amountSat,
    String? expectedOriginalTxId,
  }) async {
    final result = await _sessions.senderByRequestUri(
      network: network,
      requestUri: requestUri,
    );
    final session = switch (result) {
      Ok(:final value) => value,
      Err() => null,
    };
    if (session == null ||
        !session.isOngoing ||
        session.walletId != walletId ||
        session.amountSat != amountSat ||
        (expectedOriginalTxId != null &&
            session.originalTxId != expectedOriginalTxId)) {
      return null;
    }
    return session;
  }
}
