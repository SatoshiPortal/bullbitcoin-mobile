import 'package:exchange/exchange.dart' show Order;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:transactions/src/domain/entities/transaction.dart';

enum TransactionsRoute {
  transactions('/transactions'),
  exchangeTransactions('/transactions/exchange'),
  exportTransactions('/transactions/export'),
  transactionDetails('/transaction/:txId'),
  pendingTransactionDetails('/transaction-pending'),
  swapTransactionDetails('/transaction/swap/:swapId'),
  payjoinTransactionDetails('/transaction/payjoin/:payjoinId'),
  payjoinTransactionDetailsByTxId('/transaction/payjoin/tx/:txId'),
  orderSwapTransactionDetails('/transaction/order-swap/:localId'),
  orderTransactionDetails('/transaction/order/:orderId');

  const TransactionsRoute(this.path);

  final String path;
}

/// The view the transaction details open on. [status] is the payment status
/// (shown only when the transaction has one); [details] the transaction
/// details. Carried as the `view=details` query parameter, absent for status.
enum TransactionDetailsTab {
  status,
  details;

  static const queryParameter = 'view';

  /// The view named by the `view` query parameter, [status] when absent.
  static TransactionDetailsTab fromQuery(Map<String, String> query) =>
      query[queryParameter] == details.name ? details : status;
}

final class TransactionDetailsTarget {
  final TransactionsRoute _route;
  final String _parameter;
  final String _id;
  final String? _walletId;
  final Order? _order;

  /// What the caller already shows of the transaction, rendered at once while
  /// the details load the rest.
  final Transaction? _transaction;

  /// The details of [transaction] as a list shows it, opened on what the list
  /// already holds; null when it names nothing the details can open.
  static TransactionDetailsTarget? of(Transaction transaction) {
    final target = switch (transaction) {
      Transaction(orderSwap: final swap?) => TransactionDetailsTarget.orderSwap(
        swap.localId,
      ),
      Transaction(walletTransaction: final walletTx?) =>
        TransactionDetailsTarget.wallet(
          walletTx.txId,
          walletId: walletTx.walletId,
        ),
      Transaction(swap: final swap?) => TransactionDetailsTarget.swap(
        swap.id,
        walletId: swap.walletId,
      ),
      Transaction(payjoin: final payjoin?) => TransactionDetailsTarget.payjoin(
        payjoin.id,
      ),
      Transaction(order: final order?) => TransactionDetailsTarget._(
        TransactionsRoute.orderTransactionDetails,
        'orderId',
        order.orderId,
        null,
      ),
      _ => null,
    };
    if (target == null) return null;
    return TransactionDetailsTarget._(
      target._route,
      target._parameter,
      target._id,
      target._walletId,
      transaction,
    );
  }

  const TransactionDetailsTarget.wallet(String txId, {required String walletId})
    : this._(TransactionsRoute.transactionDetails, 'txId', txId, walletId);

  const TransactionDetailsTarget.swap(String swapId, {required String walletId})
    : this._(
        TransactionsRoute.swapTransactionDetails,
        'swapId',
        swapId,
        walletId,
      );

  const TransactionDetailsTarget.payjoin(String payjoinId)
    : this._(
        TransactionsRoute.payjoinTransactionDetails,
        'payjoinId',
        payjoinId,
      );

  const TransactionDetailsTarget.payjoinByTxId(
    String txId, {
    required String walletId,
  }) : this._(
         TransactionsRoute.payjoinTransactionDetailsByTxId,
         'txId',
         txId,
         walletId,
       );

  const TransactionDetailsTarget.orderSwap(String localId)
    : this._(TransactionsRoute.orderSwapTransactionDetails, 'localId', localId);

  /// A live flow's order travels with the route so its status renders at
  /// once. History rows use [of] instead and are enriched as partial seeds.
  TransactionDetailsTarget.order(Order order)
    : _route = TransactionsRoute.orderTransactionDetails,
      _parameter = 'orderId',
      _id = order.orderId,
      _walletId = null,
      _order = order,
      _transaction = null;

  const TransactionDetailsTarget._(
    this._route,
    this._parameter,
    this._id, [
    this._walletId,
    this._transaction,
  ]) : _order = null;

  Map<String, String> _query({
    required bool returnHome,
    required bool returnToExchange,
    required TransactionDetailsTab view,
    bool fromHistory = false,
  }) => {
    'walletId': ?_walletId,
    if (view == TransactionDetailsTab.details)
      TransactionDetailsTab.queryParameter: view.name,
    if (returnHome) 'returnHome': 'true',
    if (returnToExchange) 'returnToExchange': 'true',
    if (fromHistory) 'fromHistory': 'true',
  };

  Object? _extra(bool? isLiquid) {
    if (_order case final order?) return order;
    final walletId = _walletId;
    if (isLiquid == null ||
        walletId == null ||
        _route != TransactionsRoute.transactionDetails) {
      return _transaction;
    }
    return (txId: _id, walletId: walletId, isLiquid: isLiquid);
  }
}

/// Where a [PendingBroadcast] stands before its broadcast returns.
enum PendingBroadcastStage {
  /// Built and signed on the phone: leaving now would abandon the payment.
  signing,

  /// The broadcast request went out: it reaches the network even if the
  /// details are left.
  sending,

  /// Nothing went out: the details close, back to the sender and its error.
  failed,
}

/// A plain send announced before its broadcast is proven. The transaction
/// details open on it at once, at signing, and continue as soon as
/// [broadcast] names the transaction; [fail] closes them.
///
/// The sender built the transaction itself, so the details show what its
/// review proved until the wallet loads the transaction.
final class PendingBroadcast {
  final String walletId;
  final bool isLiquid;

  /// What the review showed, each absent when it did not know it: the sent
  /// amount and fee, the recipient of a single-recipient send, the wallet.
  final int? amountSat;
  final int? feeSat;
  final String? recipient;
  final String? fromWallet;

  final ValueNotifier<String?> _txId = ValueNotifier(null);
  final ValueNotifier<PendingBroadcastStage> _stage = ValueNotifier(
    PendingBroadcastStage.signing,
  );

  PendingBroadcast({
    required this.walletId,
    required this.isLiquid,
    this.amountSat,
    this.feeSat,
    this.recipient,
    this.fromWallet,
  });

  /// The broadcast transaction, null until the broadcast returns it.
  ValueListenable<String?> get txId => _txId;

  ValueListenable<PendingBroadcastStage> get stage => _stage;

  /// The broadcast request went out.
  void sending() {
    if (_stage.value == PendingBroadcastStage.signing) {
      _stage.value = PendingBroadcastStage.sending;
    }
  }

  /// The broadcast succeeded and returned [txId].
  void broadcast(String txId) {
    sending();
    _txId.value = txId;
  }

  /// Nothing will be broadcast for this send.
  void fail() {
    if (_txId.value == null) _stage.value = PendingBroadcastStage.failed;
  }
}

/// Where a [PendingOrder] stands while its flow moves the money.
enum PendingOrderStage {
  /// The flow is confirming the order, or signing and sending its payin; the
  /// order is shown as reviewed.
  confirming,

  /// The exchange confirmed the order, or its payin went out; the flow's
  /// reads of the order follow.
  confirmed,

  /// The flow needs the user (an error, a retry, a choice): the details
  /// close, back to the flow.
  failed,
}

/// An exchange order announced when its flow starts moving the money, before
/// the exchange confirms it. The transaction details open on it at once, the
/// status at the step the order is in and the details from the reviewed
/// order, replacing the flow's own waiting pages; [confirmed] carries the
/// order as the flow learns it, and [fail] closes them.
final class PendingOrder {
  final ValueNotifier<Order> _order;
  final ValueNotifier<PendingOrderStage> _stage = ValueNotifier(
    PendingOrderStage.confirming,
  );
  final ValueNotifier<String?> _payinTxId = ValueNotifier(null);
  bool _payjoinRequested = false;

  PendingOrder(Order order) : _order = ValueNotifier(order);

  /// The latest order the flow knows: the reviewed one until confirmed.
  ValueListenable<Order> get order => _order;

  ValueListenable<PendingOrderStage> get stage => _stage;

  /// The payin this app broadcast for the order, before the exchange may
  /// report it.
  ValueListenable<String?> get payinTxId => _payinTxId;

  /// Whether a payjoin session holds the signed payin and negotiates it:
  /// nothing is broadcast yet, and the payin goes out whatever happens here.
  bool get payjoinRequested => _payjoinRequested && _payinTxId.value == null;

  /// The exchange confirmed [order], or its payin went out: broadcast as
  /// [payinTxId], or handed to a payjoin session ([payjoinRequested]). A
  /// later call carries a newer read, such as its payout progressing.
  void confirmed(
    Order order, {
    String? payinTxId,
    bool payjoinRequested = false,
  }) {
    if (_stage.value == PendingOrderStage.failed) return;
    _payjoinRequested = _payjoinRequested || payjoinRequested;
    _payinTxId.value = payinTxId ?? _payinTxId.value;
    _order.value = order;
    _stage.value = PendingOrderStage.confirmed;
  }

  /// The flow needs the user back: an error, a retry or a choice.
  void fail() => _stage.value = PendingOrderStage.failed;
}

abstract final class TransactionsNavigation {
  static Future<void> openHistory(
    BuildContext context, {
    bool exchangeOnly = false,
  }) => context.pushNamed<void>(
    (exchangeOnly
            ? TransactionsRoute.exchangeTransactions
            : TransactionsRoute.transactions)
        .name,
  );

  static Future<void> openExport(BuildContext context) =>
      context.pushNamed<void>(TransactionsRoute.exportTransactions.name);

  /// [provenBroadcastIsLiquid] is only for a wallet transaction whose
  /// broadcast has succeeded. It passes an ephemeral indexing context, never a
  /// URL parameter, and has no effect for non-wallet targets.
  static Future<void> openDetails(
    BuildContext context,
    TransactionDetailsTarget target, {
    bool returnHome = false,
    bool returnToExchange = false,
    TransactionDetailsTab view = TransactionDetailsTab.status,
    bool? provenBroadcastIsLiquid,
    bool fromHistory = false,
  }) {
    final parameters = {target._parameter: target._id};
    final query = target._query(
      returnHome: returnHome,
      returnToExchange: returnToExchange,
      view: view,
      fromHistory: fromHistory,
    );
    final extra = target._extra(provenBroadcastIsLiquid);
    return switch (target._route) {
      TransactionsRoute.transactionDetails => _openWalletDetails(
        context,
        parameters,
        query,
        extra,
      ),
      TransactionsRoute.orderTransactionDetails => _openOrderDetails(
        context,
        parameters,
        query,
        extra,
      ),
      _ => context.pushNamed<void>(
        target._route.name,
        pathParameters: parameters,
        queryParameters: query,
        extra: extra,
      ),
    };
  }

  static Future<void> _openWalletDetails(
    BuildContext context,
    Map<String, String> parameters,
    Map<String, String> query,
    Object? extra,
  ) => context.pushNamed<void>(
    TransactionsRoute.transactionDetails.name,
    pathParameters: parameters,
    queryParameters: query,
    extra: extra,
  );

  static Future<void> _openOrderDetails(
    BuildContext context,
    Map<String, String> parameters,
    Map<String, String> query,
    Object? extra,
  ) => context.pushNamed<void>(
    TransactionsRoute.orderTransactionDetails.name,
    pathParameters: parameters,
    queryParameters: query,
    extra: extra,
  );

  /// Opens the details of an exchange order whose confirmation is still
  /// running; see [PendingOrder]. The returned future completes when the
  /// screen closes.
  static Future<void> openPendingOrder(
    BuildContext context,
    PendingOrder pending,
  ) => context.pushNamed<void>(
    TransactionsRoute.orderTransactionDetails.name,
    pathParameters: {'orderId': pending.order.value.orderId},
    // The flow's own pages stay behind: Close returns to the exchange.
    queryParameters: const {'returnToExchange': 'true'},
    extra: pending,
  );

  /// Opens the details of a plain send whose broadcast is still running; see
  /// [PendingBroadcast]. The returned future completes when the screen closes.
  static Future<void> openPendingBroadcast(
    BuildContext context,
    PendingBroadcast pending, {
    TransactionDetailsTab view = TransactionDetailsTab.status,
  }) => context.pushNamed<void>(
    TransactionsRoute.pendingTransactionDetails.name,
    queryParameters: {
      'walletId': pending.walletId,
      if (view == TransactionDetailsTab.details)
        TransactionDetailsTab.queryParameter: view.name,
      'returnHome': 'true',
    },
    extra: pending,
  );

  static void goToDetails(
    BuildContext context,
    TransactionDetailsTarget target, {
    bool returnHome = false,
    bool returnToExchange = false,
    TransactionDetailsTab view = TransactionDetailsTab.status,
  }) => context.goNamed(
    target._route.name,
    pathParameters: {target._parameter: target._id},
    queryParameters: target._query(
      returnHome: returnHome,
      returnToExchange: returnToExchange,
      view: view,
    ),
  );
}
