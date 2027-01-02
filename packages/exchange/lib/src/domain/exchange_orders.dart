import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'entities/btc_network.dart';
import 'entities/dca.dart';
import 'entities/order.dart';
import 'entities/sepa_payment_processor.dart';
import 'exchange_call_result.dart';
import 'exchange_failure.dart';
import 'order_create_matching.dart';

enum ExchangeOrdersFreshness { cached, partial, complete, stale }

/// Snapshot emitted by [ExchangeOrders.watchOrders].
final class ExchangeOrdersSnapshot {
  final List<Order> orders;
  final ExchangeOrdersFreshness freshness;
  final ExchangeFailure? failure;

  const ExchangeOrdersSnapshot({
    required this.orders,
    required this.freshness,
    this.failure,
  }) : assert(
         (freshness == ExchangeOrdersFreshness.stale) == (failure != null),
       );

  bool get isTerminal =>
      freshness == ExchangeOrdersFreshness.complete ||
      freshness == ExchangeOrdersFreshness.stale;
}

/// Orders for the selected backend; requests require the matching session.
abstract interface class ExchangeOrders {
  /// [payjoinBip21] replaces [toAddress] on the wire when set: the exchange then
  /// pays through payjoin, extracting the payout address from the URI. The two
  /// are mutually exclusive and cannot be swapped after the order exists.
  ///
  /// [toInvoice] says [toAddress] is a BOLT11 invoice. [ownerFullName] names who
  /// receives the payout, required by the exchange when [isOwner] is false.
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
    String? ownerFullName,
    bool toInvoice = false,
    String? payjoinBip21,
  });

  /// Whether the Lightning address [address] can receive the payout of the
  /// order [orderId]: the exchange asks it for an invoice of that amount.
  @useResult
  Future<Result<bool, ExchangeFailure>> canReceiveAtLightningAddress(
    String address, {
    required String orderId,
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

  /// Only an order nothing was paid for can be cancelled; the exchange refuses
  /// any other.
  @useResult
  Future<ExchangeWrite<Order>> cancelOrder(String orderId);
  @useResult
  Future<ExchangeWrite<BuyOrder>> accelerateBuyOrder(String orderId);

  /// Pays a bought order's bitcoin to another destination. On Lightning,
  /// [destination] is an invoice when [isInvoice]. [ownerName] is whose wallet
  /// it is, null for the user's own.
  @useResult
  Future<ExchangeWrite<BuyOrder>> changeBuyPayout(
    String orderId, {
    required BtcNetwork network,
    required String destination,
    bool isInvoice = false,
    String? ownerName,
  });
  @useResult
  Future<Result<Order, ExchangeFailure>> getOrder(String orderId);

  /// No matching transaction or no stored session returns `Ok(null)`.
  /// Rejected rows make an absent transaction uncertain and return a failure.
  @useResult
  Future<Result<Order?, ExchangeFailure>> getOrderByTxId(String txId);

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

  /// Previews a warm cache before requesting the network, or emits cumulative
  /// partial snapshots during a cold backfill. Closes after one complete
  /// snapshot, stale fallback, or failure. As with [getOrders], these
  /// projections are display-only.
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
