import 'package:bull_payjoin/bull_payjoin.dart';

/// What the transaction details must explain about a Payjoin this wallet
/// receives. The status row already names the session state; this decides which
/// explanation belongs under it, so a receiver is never left with a bare
/// "Aborted" or "Expired" and no reason.
///
/// The receive page owned these explanations while it stayed on screen. It now
/// hands its payment to the details, which are the only screen left.
enum PayjoinReceiverOutcome {
  /// Nothing to explain: the Payjoin completed, or is still under way.
  none,

  /// The engine declined the payment because it was below the configured
  /// receive minimum, before any negotiation: the original was broadcast as a
  /// regular transaction.
  belowMinimum,

  /// No Payjoin completed and the original was broadcast instead, so the
  /// payment landed as a regular transaction.
  receivedWithoutPayjoin,

  /// The session's window closed. The original is still available to broadcast
  /// manually: the payment has been proposed but is not on chain yet.
  expired,

  /// The session's window closed and no original was ever captured: no payment
  /// arrived and there is nothing to broadcast.
  expiredWithoutPayment,
}

/// The outcome to explain for a Payjoin receiver, from the status the details
/// display (see `Transaction.displayPayjoinStatus`) and the current receive
/// minimum.
///
/// [minimumAmountSat] is the stored receive policy minimum; a decline below it
/// is the only way a receiver session aborts without a proposal. When the
/// minimum is unknown ([minimumAmountSat] is null), the explanation falls back
/// to the generic one rather than guessing that a payment was below it.
PayjoinReceiverOutcome payjoinReceiverOutcome(
  PayjoinReceiverSession payjoin, {
  required PayjoinStatus displayStatus,
  required int? minimumAmountSat,
  required DateTime now,
}) {
  switch (displayStatus) {
    case PayjoinStatus.aborted:
      final amountSat = payjoin.amountSat;
      final belowMinimum =
          amountSat != null &&
          minimumAmountSat != null &&
          amountSat < minimumAmountSat;
      return belowMinimum
          ? PayjoinReceiverOutcome.belowMinimum
          : PayjoinReceiverOutcome.receivedWithoutPayjoin;
    case PayjoinStatus.expired:
      return payjoin.canManuallyBroadcastOriginalAt(now)
          ? PayjoinReceiverOutcome.expired
          : PayjoinReceiverOutcome.expiredWithoutPayment;
    case PayjoinStatus.started:
    case PayjoinStatus.requested:
    case PayjoinStatus.proposed:
    case PayjoinStatus.completed:
      return PayjoinReceiverOutcome.none;
  }
}

/// Whether a receiver's fallback deadline is close enough to count down: the
/// session is still under way, the original can be broadcast manually, and it
/// ends within the hour. The countdown and the broadcast action read the same
/// condition, so the countdown never outlives the action it counts down to.
bool payjoinReceiverCountdownVisible(
  PayjoinReceiverSession payjoin, {
  required DateTime now,
}) {
  return payjoin.isOngoing &&
      payjoin.canManuallyBroadcastOriginalAt(now) &&
      payjoin.expiresAt.difference(now) <= const Duration(hours: 1);
}
