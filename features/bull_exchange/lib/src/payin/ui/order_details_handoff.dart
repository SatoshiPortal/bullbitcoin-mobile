import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:transactions/routes.dart';

/// The transaction details a flow opens as its Confirm is accepted: the
/// payment status plays from there instead of the flow's own waiting pages.
/// The flow reports each state; the details close only when the flow needs
/// the user back (an error, a retry, a choice), and open again when the next
/// attempt starts working.
final class OrderDetailsHandoff {
  final void Function(PendingOrder pending) _open;
  PendingOrder? _pending;

  OrderDetailsHandoff(this._open);

  /// Opens on the transactions feature's own route, from [context].
  OrderDetailsHandoff.of(BuildContext Function() context)
    : this(
        (pending) =>
            TransactionsNavigation.openPendingOrder(context(), pending),
      );

  /// Whether details are open for the running attempt: the flow's done page
  /// then does not open them a second time.
  bool get isOpen =>
      _pending != null && _pending?.stage.value != PendingOrderStage.failed;

  /// The flow works on [order] without the user: its details open, once per
  /// attempt.
  void working(Order order) {
    if (isOpen) return;
    final pending = PendingOrder(order);
    _pending = pending;
    _open(pending);
  }

  /// The exchange confirmed [order], or its payin [payinTxId] went out; a
  /// later call carries a newer read.
  void confirmed(
    Order order, {
    String? payinTxId,
    bool payjoinRequested = false,
  }) => _pending?.confirmed(
    order,
    payinTxId: payinTxId,
    payjoinRequested: payjoinRequested,
  );

  /// The flow needs the user: the details close, back to its page.
  void fail() {
    if (isOpen) _pending?.fail();
  }

  /// One state of an app-wallet payin: in flight it opens or keeps the
  /// details, sent it carries the transaction, and anything that asks the
  /// user for an action returns to the flow.
  void paying(PayinState<Object?> payin) {
    switch (payin) {
      case PayinBuilding(:final order) ||
          PayinBroadcasting(:final order) ||
          PayinRechecking(:final order) ||
          PayinVerifying(:final order):
        working(order);
      // The payjoin session owns the payin now and outlives this flow: it
      // broadcasts the proposal or the original. Leaving is safe from here,
      // though nothing is on chain yet.
      case PayinPayjoinNegotiating(:final order):
        working(order);
        confirmed(order, payjoinRequested: true);
      case PayinWatching(:final order, :final txid) ||
          PayinCompleted(:final order, :final txid):
        working(order);
        confirmed(order, payinTxId: txid);
      case PayinWriteRefused() ||
          PayinSendFailed() ||
          PayinRecheckFailed() ||
          PayinPayjoinPaused() ||
          PayinUnseen() ||
          PayinUnverified() ||
          PayinExternal() ||
          PayinExternalLeaving() ||
          PayinRefusedByExchange() ||
          PayinQuoteLapsed() ||
          PayinOrderEnded() ||
          PayinDepositRefused() ||
          PayinLeft() ||
          PayinLeftPending() ||
          PayinSessionEnded():
        fail();
    }
  }
}
