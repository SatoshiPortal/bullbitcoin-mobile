import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'entities/btc_network.dart';
import 'entities/dca.dart';
import 'entities/order.dart';
import 'entities/sepa_payment_processor.dart';
import 'exchange_call_result.dart';
import 'exchange_failure.dart';
import 'order_create_matching.dart';

/// Cached regular exchange orders returned without network I/O.
final class CachedExchangeOrders {
  final List<Order> orders;
  final bool isWarm;

  const CachedExchangeOrders({required this.orders, required this.isWarm});
}

/// Snapshot emitted by [ExchangeOrders.watchOrders].
final class ExchangeOrdersSnapshot {
  final List<Order> orders;
  final bool isComplete;

  const ExchangeOrdersSnapshot({
    required this.orders,
    required this.isComplete,
  });
}

/// Orders for the selected backend; requests require the matching session.
abstract interface class ExchangeOrders {
  /// [payjoinBip21] replaces [toAddress] on the wire when set: the exchange then
  /// pays through payjoin, extracting the payout address from the URI. The two
  /// are mutually exclusive and cannot be swapped after the order exists.
  ///
  /// A create that may have reached the server is [WriteOutcomeUnknown] (the
  /// order may exist), never a failure that invites a second create.
  @useResult
  Future<ExchangeWrite<BuyOrder>> placeBuyOrder({
    required String toAddress,
    required OrderAmount orderAmount,
    required FiatCurrency currency,
    required BtcNetwork network,
    required bool isOwner,
    String? payjoinBip21,
  });

  /// [usePayjoin] asks the exchange to receive the payin through payjoin, which
  /// makes it publish a `bip21URI` on the returned order. Bitcoin on-chain only.
  ///
  /// The buy, sell, pay and withdrawal creates answer [ExchangeWrite]: a create
  /// that may have reached the server is [WriteOutcomeUnknown] (the order may
  /// exist), never a failure that invites a second create.
  @useResult
  Future<ExchangeWrite<SellOrder>> placeSellOrder({
    required OrderAmount orderAmount,
    required FiatCurrency currency,
    required BtcNetwork network,
    bool usePayjoin = false,
  });
  @useResult
  Future<ExchangeWrite<FiatPaymentOrder>> placePayOrder({
    required OrderAmount orderAmount,
    required String recipientId,
    required BtcNetwork network,
    String? paymentDescription,
    SepaPaymentProcessor? paymentProcessor,
    bool usePayjoin = false,
    String? securityQuestion,
    String? securityAnswer,
  });
  @useResult
  Future<ExchangeWrite<WithdrawOrder>> placeWithdrawalOrder({
    required double fiatAmount,
    required String recipientId,
    SepaPaymentProcessor? paymentProcessor,
    String? securityQuestion,
    String? securityAnswer,
  });

  /// A reply of another order type, or one that can't be mapped, is
  /// [WriteOutcomeUnknown]: the order may be confirmed.
  @useResult
  Future<ExchangeWrite<BuyOrder>> confirmBuyOrder(String orderId);

  /// An optional update uses the same session as the confirmation. Its
  /// failure leaves the confirmed withdrawal successful.
  @useResult
  Future<ExchangeWrite<WithdrawOrder>> confirmWithdrawOrder(
    String orderId, {
    ({
      String recipientId,
      String email,
      String? securityQuestion,
      String? securityAnswer,
    })?
    interacUpdate,
  });
  @useResult
  Future<Result<BuyOrder, ExchangeFailure>> refreshBuyOrder(String orderId);
  @useResult
  Future<Result<SellOrder, ExchangeFailure>> refreshSellOrder(String orderId);
  @useResult
  Future<Result<FiatPaymentOrder, ExchangeFailure>> refreshPayOrder(
    String orderId,
  );
  @useResult
  Future<ExchangeWrite<BuyOrder>> accelerateBuyOrder(String orderId);
  @useResult
  Future<Result<Order, ExchangeFailure>> getOrder(String orderId);

  /// No matching transaction or no stored session returns `Ok(null)`.
  /// Rejected rows make an absent transaction uncertain and return a failure.
  @useResult
  Future<Result<Order?, ExchangeFailure>> getOrderByTxId(String txId);

  /// Instant local cache read (zero network I/O) for passive history display.
  /// Returns an empty cold result when unauthenticated, non-active, or degraded.
  /// Returns the same display-only, potentially minimized projections as
  /// [getOrders]; never use them for pay-in, flow, or other financial actions.
  /// Use [getOrder] for full details or [findCreatedOrder] for create recovery.
  @useResult
  Future<Result<CachedExchangeOrders, ExchangeFailure>> getCachedOrders({
    int? limit,
    int? offset,
    OrderType? type,
  });

  /// No stored session returns an empty history, not proof of no pending orders.
  /// Uses incremental head sync + periodic full reconciliation when cache is
  /// available. Orders are display-only, potentially partial projections: they
  /// can omit `paymentDescription`, `referenceNumber`, `originName`,
  /// `originCedula`, beneficiary details behind `recipientToDisplay`,
  /// `lightningInvoice`, `bip21URI`, `lnUrl`, and `message.message`.
  /// Never use them for pay-in, flow, or other financial actions. Use [getOrder]
  /// for full details or [findCreatedOrder] for create recovery.
  @useResult
  Future<Result<List<Order>, ExchangeFailure>> getOrders({
    int? limit,
    int? offset,
    OrderType? type,
  });

  /// Emits zero or more cumulative, display-only partial projections during a
  /// cold backfill, then exactly one complete snapshot or failure and closes.
  @useResult
  Stream<Result<ExchangeOrdersSnapshot, ExchangeFailure>> watchOrders();

  /// Searches live orders for recovery after an uncertain create. Returns
  /// `Ok(null)` only after a complete scan without rejected rows.
  @useResult
  Future<Result<Order?, ExchangeFailure>> findCreatedOrder(
    OrderCreateSent sent,
    DateTime sentAt,
  );

  /// A create that may have reached the server without a readable answer,
  /// including a created DCA whose reply can't be mapped, is
  /// [WriteOutcomeUnknown]: the recurring buy may exist.
  @useResult
  Future<ExchangeWrite<Dca>> createDca({
    required double amount,
    required FiatCurrency currency,
    required DcaBuyFrequency frequency,
    required BtcNetwork network,
    required String address,
  });
}
