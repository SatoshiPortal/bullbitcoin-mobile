import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'entities/limit_order.dart';
import 'entities/limit_order_draft.dart';
import 'entities/limit_order_rate.dart';
import 'exchange_access.dart';
import 'exchange_call_result.dart';
import 'exchange_failure.dart';

/// Why the exchange refused a limit-order create, read from its code.
enum LimitOrderRefusal {
  /// The account already has the maximum of active limit orders.
  maximumActive,

  /// The payout address is not one the exchange accepts.
  invalidAddress,

  /// Any other refusal: nothing was created.
  other,
}

LimitOrderRefusal limitOrderRefusalOf(ExchangeRefusal refusal) =>
    switch (refusal.apiCode) {
      'ERR_ORDTRG_LOMAX429' => LimitOrderRefusal.maximumActive,
      'ERR_ORDTRG_ADDR400' => LimitOrderRefusal.invalidAddress,
      _ => LimitOrderRefusal.other,
    };

/// Result of a strict exhaustive `listActiveAuthorized` scan combining the
/// display list with financial action authorization (capacity reservation and
/// guard consistency).
final class LimitOrderActiveSnapshot {
  static const maxActiveLimitOrders = 5;

  final List<LimitOrder> orders;
  final int effectiveOpenCount;
  final bool hasUnresolvedContradiction;

  const LimitOrderActiveSnapshot({
    required this.orders,
    required this.effectiveOpenCount,
    required this.hasUnresolvedContradiction,
  });

  bool get canCreate =>
      !hasUnresolvedContradiction && effectiveOpenCount < maxActiveLimitOrders;
  bool get canCancelAll => !hasUnresolvedContradiction && orders.isNotEmpty;
}

/// Limit-order queries and commands. The Exchange session selects the backend.
abstract interface class ExchangeLimitOrders {
  /// Instant local cache read of open limit orders for passive display only.
  @useResult
  Future<Result<List<LimitOrder>, ExchangeFailure>> listActiveCached();

  /// Recent active orders for passive display. A single page is not proof of
  /// absence or sufficient to authorize an action; use [listActiveAuthorized].
  @useResult
  Future<Result<List<LimitOrder>, ExchangeFailure>> listActive();

  /// Strict exhaustive active limit-order scan returning both display orders
  /// and financial action authorization state.
  @useResult
  Future<Result<LimitOrderActiveSnapshot, ExchangeFailure>>
  listActiveAuthorized();

  /// The most recent limit orders in every status, newest first.
  @useResult
  Future<Result<List<LimitOrder>, ExchangeFailure>> listRecent();
  @useResult
  Future<Result<LimitOrder, ExchangeFailure>> get(String id);

  /// [WriteOutcomeUnknown] means the order may exist: re-read the recent
  /// limit orders ([findCreatedLimitOrder]) before creating again.
  @useResult
  Future<ExchangeWrite<LimitOrder>> create(LimitOrderDraft draft);

  /// Records a durable `'pending_create'` (or `'terminal'`) guard when a
  /// limit-order creation is confirmed via recovery (`CreatedOrderFound`),
  /// bound strictly to the originating [session].
  Future<void> recordRecoveredCreation(
    LimitOrder order, {
    required ExchangeSession session,
  });
  @useResult
  Future<Result<LimitOrder, ExchangeFailure>> cancel(String id);
  @useResult
  Future<Result<List<LimitOrder>, ExchangeFailure>> cancelAll();
  @useResult
  Future<Result<LimitOrderRate, ExchangeFailure>> getRate(String currencyCode);

  /// The rate bitcoin is sold at for [currencyCode]: its user price is what
  /// a sell order pays per bitcoin, where [getRate]'s is what a buy costs.
  @useResult
  Future<Result<LimitOrderRate, ExchangeFailure>> getSellRate(
    String currencyCode,
  );
}

final class ExchangeLimitOrdersImpl implements ExchangeLimitOrders {
  final Future<Result<List<LimitOrder>, ExchangeFailure>> Function()
  _listCached;
  final Future<Result<List<LimitOrder>, ExchangeFailure>> Function() _list;
  final Future<Result<LimitOrderActiveSnapshot, ExchangeFailure>> Function()
  _listAuthorized;
  final Future<Result<List<LimitOrder>, ExchangeFailure>> Function()
  _listRecent;
  final Future<Result<LimitOrder, ExchangeFailure>> Function(String) _get;
  final Future<ExchangeWrite<LimitOrder>> Function(LimitOrderDraft) _create;
  final Future<void> Function(LimitOrder, ExchangeSession)
  _recordRecoveredCreation;
  final Future<Result<LimitOrder, ExchangeFailure>> Function(String) _cancel;
  final Future<Result<List<LimitOrder>, ExchangeFailure>> Function() _cancelAll;
  final Future<Result<LimitOrderRate, ExchangeFailure>> Function(String) _rate;
  final Future<Result<LimitOrderRate, ExchangeFailure>> Function(String)
  _sellRate;

  const ExchangeLimitOrdersImpl({
    Future<Result<List<LimitOrder>, ExchangeFailure>> Function()? listCached,
    required this._list,
    Future<Result<LimitOrderActiveSnapshot, ExchangeFailure>> Function()?
    listAuthorized,
    required this._listRecent,
    required this._get,
    required this._create,
    Future<void> Function(LimitOrder, ExchangeSession)? recordRecoveredCreation,
    required this._cancel,
    required this._cancelAll,
    required this._rate,
    required this._sellRate,
  }) : _listCached = listCached ?? _emptyCached,
       _listAuthorized = listAuthorized ?? _fallbackAuthorized,
       _recordRecoveredCreation = recordRecoveredCreation ?? _noopRecovered;

  static Future<Result<List<LimitOrder>, ExchangeFailure>>
  _emptyCached() async => const Ok(<LimitOrder>[]);

  static Future<Result<LimitOrderActiveSnapshot, ExchangeFailure>>
  _fallbackAuthorized() async =>
      const Err(ExchangeUnexpectedFailure('listActiveAuthorized not wired'));

  static Future<void> _noopRecovered(LimitOrder _, ExchangeSession _) async {}

  @override
  Future<Result<List<LimitOrder>, ExchangeFailure>> listActiveCached() =>
      _listCached();
  @override
  Future<Result<List<LimitOrder>, ExchangeFailure>> listActive() => _list();
  @override
  Future<Result<LimitOrderActiveSnapshot, ExchangeFailure>>
  listActiveAuthorized() => _listAuthorized();
  @override
  Future<Result<List<LimitOrder>, ExchangeFailure>> listRecent() =>
      _listRecent();
  @override
  Future<Result<LimitOrder, ExchangeFailure>> get(String id) => _get(id);
  @override
  Future<ExchangeWrite<LimitOrder>> create(LimitOrderDraft draft) =>
      _create(draft);
  @override
  Future<void> recordRecoveredCreation(
    LimitOrder order, {
    required ExchangeSession session,
  }) => _recordRecoveredCreation(order, session);
  @override
  Future<Result<LimitOrder, ExchangeFailure>> cancel(String id) => _cancel(id);
  @override
  Future<Result<List<LimitOrder>, ExchangeFailure>> cancelAll() => _cancelAll();
  @override
  Future<Result<LimitOrderRate, ExchangeFailure>> getRate(
    String currencyCode,
  ) => _rate(currencyCode);
  @override
  Future<Result<LimitOrderRate, ExchangeFailure>> getSellRate(
    String currencyCode,
  ) => _sellRate(currencyCode);
}
