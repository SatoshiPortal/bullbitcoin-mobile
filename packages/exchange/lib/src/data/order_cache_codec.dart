import 'dart:convert';

import 'package:bbx_api/bbx_api.dart' as bbx;
import 'package:primitives/primitives.dart';

import '../domain/entities/limit_order.dart';
import '../domain/entities/order.dart';
import 'limit_order_status_wire.dart';
import 'order_status_wire.dart';
import 'storage/exchange_order_cache_storage.dart';

/// Virtual rank for an ID absent from an incoming live response.
const absentLifecycleRank = -2;

/// Total monotonic lifecycle rank for [OrderStatus].
int orderStatusRank(OrderStatus status) => switch (status) {
  OrderStatus.unknown => -1,
  OrderStatus.awaitingConfirmation => 0,
  OrderStatus.inProgress => 1,
  OrderStatus.completed ||
  OrderStatus.canceled ||
  OrderStatus.expired ||
  OrderStatus.orderExpired ||
  OrderStatus.rejected ||
  OrderStatus.failed => 2,
};

/// Total monotonic lifecycle rank for [LimitOrderStatus].
int limitOrderStatusRank(LimitOrderStatus status) => switch (status) {
  LimitOrderStatus.unknown => -1,
  LimitOrderStatus.active => 0,
  LimitOrderStatus.executed ||
  LimitOrderStatus.cancelled ||
  LimitOrderStatus.expired ||
  LimitOrderStatus.failed => 1,
};

/// Conservative terminal classification for an [bbx.OrderSummary].
/// For [OrderStatus.completed], requires payin and payout statuses (when
/// present) to also be terminal; for cancellation, rejection, failure, or
/// expiry statuses, [OrderStatus.isTerminal] is authoritative on its own so
/// `is_terminal` and terminal guards never disagree.
bool isOrderSummaryTerminal(bbx.OrderSummary summary) {
  final orderStatus = orderStatusFromWire(summary.orderStatus);
  if (!orderStatus.isTerminal) return false;
  if (orderStatus == OrderStatus.completed) {
    if (summary.payinStatus != null &&
        !payinStatusFromWire(summary.payinStatus).isTerminal) {
      return false;
    }
    if (summary.payoutStatus != null &&
        !payoutStatusFromWire(summary.payoutStatus).isTerminal) {
      return false;
    }
  }
  return true;
}

/// Whether [status] is the renewable regular-order status
/// (`OrderStatus.expired` = `'Payment deadline expired'`).
bool isRenewableExpiredOrderStatus(OrderStatus status) =>
    status == OrderStatus.expired;

/// Whether [status] is a permanent non-renewable regular-order terminal status.
bool isPermanentTerminalOrderStatus(OrderStatus status) =>
    status.isTerminal && !isRenewableExpiredOrderStatus(status);

/// Strict allowlist projection of [bbx.OrderSummary] for encrypted SQLite
/// display caching. Excludes PII, free-text notes, and bearer payment secrets
/// (`securityQuestion`, `securityAnswer`, `lnUrl`, `lightningInvoice`,
/// `lightningVoucherExpiresAt`, `bip21URI`, `lightningAddress`,
/// `beneficiaryName`, `beneficiaryLabel`, `beneficiaryAccountNumber`,
/// `beneficiaryETransferAddress`, `originName`, `originCedula`,
/// `paymentDescription`, `referenceNumber`, `message.message`).
bbx.OrderSummary minimizeOrderSummaryForCache(bbx.OrderSummary s) =>
    bbx.OrderSummary(
      orderId: s.orderId,
      orderType: s.orderType,
      orderSubtype: s.orderSubtype,
      orderNumber: s.orderNumber,
      exchangeRateAmount: s.exchangeRateAmount,
      exchangeRateCurrency: s.exchangeRateCurrency,
      indexRateAmount: s.indexRateAmount,
      indexRateCurrency: s.indexRateCurrency,
      payinAmount: s.payinAmount,
      payinCurrency: s.payinCurrency,
      payoutAmount: s.payoutAmount,
      payoutCurrency: s.payoutCurrency,
      orderStatus: s.orderStatus,
      payinStatus: s.payinStatus,
      payoutStatus: s.payoutStatus,
      scheduledPayoutTime: s.scheduledPayoutTime,
      createdAt: s.createdAt,
      completedAt: s.completedAt,
      message: switch (s.message?.code) {
        final code? => bbx.OrderMessage(code: code),
        null => null,
      },
      sentAt: s.sentAt,
      payinMethod: s.payinMethod,
      payoutMethod: s.payoutMethod,
      triggerType: s.triggerType,
      confirmationDeadline: s.confirmationDeadline,
      bitcoinTransactionId: s.bitcoinTransactionId,
      isPPBitcoinOutUpdatable: s.isPPBitcoinOutUpdatable,
      payinAmountChanged: s.payinAmountChanged,
      bitcoinAddress: s.bitcoinAddress,
      liquidAddress: s.liquidAddress,
      liquidTransactionId: s.liquidTransactionId,
      unbatchedBuyOnchainFees: s.unbatchedBuyOnchainFees,
      payjoinDetails: s.payjoinDetails,
    );

/// Strict allowlist projection of [bbx.LimitOrder] for encrypted SQLite
/// display caching. Excludes `address` and `executedOrderId`.
bbx.LimitOrder minimizeLimitOrderForCache(bbx.LimitOrder o) => bbx.LimitOrder(
  limitOrderId: o.limitOrderId,
  limitOrderNumber: o.limitOrderNumber,
  fiatAmount: o.fiatAmount,
  currencyCode: o.currencyCode,
  limitPrice: o.limitPrice,
  estimatedBtcAmount: o.estimatedBtcAmount,
  status: o.status,
  createdAt: o.createdAt,
  expiresAt: o.expiresAt,
  executedAt: o.executedAt,
  cancelledAt: o.cancelledAt,
);

/// Builds a [CachedOrderRow] from a wire [bbx.OrderSummary], or returns `null`
/// if `createdAt` cannot be parsed as a UTC timestamp.
CachedOrderRow? cachedOrderRowOf(
  bbx.OrderSummary summary, {
  required bool fromListSync,
  required int updatedAtMs,
}) {
  final createdAt = DateTime.tryParse(summary.createdAt);
  if (createdAt == null) return null;
  final minimized = minimizeOrderSummaryForCache(summary);
  final status = orderStatusFromWire(summary.orderStatus);
  final deadlineRaw = summary.confirmationDeadline;
  final confirmationDeadlineMs = deadlineRaw == null
      ? null
      : DateTime.tryParse(deadlineRaw)?.toUtc().millisecondsSinceEpoch;
  final row = (
    orderId: summary.orderId,
    createdAtMs: createdAt.toUtc().millisecondsSinceEpoch,
    orderType: summary.orderType,
    isTerminal: isOrderSummaryTerminal(summary),
    fromListSync: fromListSync,
    payloadVersion: exchangeOrderCachePayloadVersion,
    bitcoinTxId: summary.bitcoinTransactionId,
    liquidTxId: summary.liquidTransactionId,
    payjoinTxId: summary.payjoinDetails?.txid,
    payloadJson: jsonEncode(bbx.encodeOrderSummary(minimized)),
    updatedAtMs: updatedAtMs,
    statusValue: status.value,
    confirmationDeadlineMs: confirmationDeadlineMs,
  );
  // Verify minimized payload round-trips cleanly before persisting.
  if (decodeCachedOrderSummary(row) == null) return null;
  return row;
}

/// Decodes a cached [CachedOrderRow] payload back into an [bbx.OrderSummary].
bbx.OrderSummary? decodeCachedOrderSummary(CachedOrderRow row) {
  if (row.payloadVersion != exchangeOrderCachePayloadVersion) return null;
  try {
    final decoded = jsonDecode(row.payloadJson);
    if (decoded is! Map<String, dynamic>) return null;
    return switch (bbx.decodeOrderSummary(decoded)) {
      Ok(:final value) => value,
      Err() => null,
    };
  } on FormatException {
    return null;
  }
}

/// Builds a [CachedLimitOrderRow] from a wire [bbx.LimitOrder], or returns
/// `null` if `createdAt` cannot be parsed.
CachedLimitOrderRow? cachedLimitOrderRowOf(
  bbx.LimitOrder order, {
  required int updatedAtMs,
}) {
  final createdAt = DateTime.tryParse(order.createdAt);
  if (createdAt == null) return null;
  final minimized = minimizeLimitOrderForCache(order);
  final status = limitOrderStatusFromWire(order.status);
  return (
    limitOrderId: order.limitOrderId,
    createdAtMs: createdAt.toUtc().millisecondsSinceEpoch,
    isOpen: !status.isTerminal,
    payloadVersion: exchangeOrderCachePayloadVersion,
    payloadJson: jsonEncode(bbx.encodeLimitOrder(minimized)),
    updatedAtMs: updatedAtMs,
  );
}

/// Decodes a cached [CachedLimitOrderRow] payload back into a [bbx.LimitOrder].
bbx.LimitOrder? decodeCachedLimitOrder(CachedLimitOrderRow row) {
  if (row.payloadVersion != exchangeOrderCachePayloadVersion) return null;
  try {
    final decoded = jsonDecode(row.payloadJson);
    if (decoded is! Map<String, dynamic>) return null;
    return switch (bbx.decodeLimitOrder(decoded)) {
      Ok(:final value) => value,
      Err() => null,
    };
  } on FormatException {
    return null;
  }
}

/// Builds an [OrderGuardRecord] for a terminal [Order], or `null` if the order
/// is not terminal or is a renewable [OrderStatus.expired] without a valid
/// `confirmationDeadline`.
OrderGuardRecord? terminalOrderGuardOf(Order order) {
  final status = order.orderStatus;
  if (!status.isTerminal) return null;
  if (status == OrderStatus.completed &&
      (!order.payinStatus.isTerminal || !order.payoutStatus.isTerminal)) {
    return null;
  }
  if (isRenewableExpiredOrderStatus(status)) {
    final deadline = order.confirmationDeadline;
    if (deadline == null) return null;
    return (
      itemId: order.orderId,
      kind: OrderGuardKind.terminal,
      statusValue: status.value,
      referenceDeadlineMs: deadline.toUtc().millisecondsSinceEpoch,
    );
  }
  return (
    itemId: order.orderId,
    kind: OrderGuardKind.terminal,
    statusValue: status.value,
    referenceDeadlineMs: null,
  );
}

/// Builds an [OrderGuardRecord] for a terminal [LimitOrder], or `null` if open.
OrderGuardRecord? terminalLimitOrderGuardOf(LimitOrder order) {
  if (order.isOpen) return null;
  return (
    itemId: order.id,
    kind: OrderGuardKind.terminal,
    statusValue: order.status.value,
    referenceDeadlineMs: null,
  );
}

/// Builds a durable `'pending_create'` reservation guard for a confirmed
/// created [LimitOrder] (always `statusValue = 'ACTIVE'`).
OrderGuardRecord pendingCreateLimitOrderGuardOf(String limitOrderId) => (
  itemId: limitOrderId,
  kind: OrderGuardKind.pendingCreate,
  statusValue: LimitOrderStatus.active.value,
  referenceDeadlineMs: null,
);
