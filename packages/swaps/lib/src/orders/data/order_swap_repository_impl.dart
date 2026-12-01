import 'dart:async';
import 'dart:math';

import 'package:primitives/primitives.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:swaps/src/orders/data/datasources/exchange_public_api_datasource.dart';
import 'package:swaps/src/orders/data/datasources/order_swap_local_datasource.dart';
import 'package:swaps/src/orders/data/mappers/order_swap_mapper.dart';
import 'package:swaps/src/orders/data/mappers/order_swap_quote_mapper.dart';
import 'package:swaps/src/orders/data/mappers/order_swap_record_mapper.dart';
import 'package:swaps/src/orders/data/order_swap_amount_codec.dart';
import 'package:swaps/src/orders/data/order_swaps_table.drift.dart'
    show OrderSwapRow;
import 'package:swaps/order_swaps.dart';

class OrderSwapRepositoryImpl implements OrderSwaps {
  final ExchangePublicApiDatasource _testnetRemote;
  final ExchangePublicApiDatasource _mainnetRemote;
  final OrderSwapLocalDatasource _local;
  final DateTime Function() _now;
  final String Function() _newLocalId;
  final String Function() _newRequestId;
  final StreamController<bool> _appUpdateRequiredController =
      StreamController<bool>.broadcast(sync: true);
  Future<void> _createQueue = Future.value();
  final Map<String, Future<void>> _recordQueues = {};
  bool _isAppUpdateRequired = false;

  OrderSwapRepositoryImpl(
    this._testnetRemote,
    this._mainnetRemote,
    this._local, {
    DateTime Function()? now,
    String Function()? newLocalId,
    String Function()? newRequestId,
  }) : _now = now ?? _utcNow,
       _newLocalId = newLocalId ?? _randomLocalId,
       _newRequestId = newRequestId ?? (() => 'mobile-${_randomLocalId()}');

  @override
  bool get isAppUpdateRequired => _isAppUpdateRequired;

  @override
  Stream<bool> watchAppUpdateRequired() => _appUpdateRequiredController.stream;

  @override
  Future<Result<OrderSwapQuote, SwapFailure>> getQuote({
    required Network network,
    required BigInt amountSat,
    required bool isInAmountFixed,
    required OrderSwapNetwork inNetwork,
    required OrderSwapNetwork outNetwork,
  }) async {
    final remote = _remote(network);
    if (remote == null) {
      log.warning(
        '[OrderSwap] quote refused network=${network.persistenceCode} '
        'route=${inNetwork.name}->${outNetwork.name}',
      );
      return const Err(SwapUnsupportedNetworkFailure());
    }
    try {
      log.info(
        '[OrderSwap] quote network=${network.persistenceCode} '
        'route=${inNetwork.name}->${outNetwork.name} '
        'amountSat=$amountSat fixedInput=$isInAmountFixed',
      );
      final model = await remote.getBestSwapOption(
        amountSat: amountSat,
        isInAmountFixed: isInAmountFixed,
        inNetwork: inNetwork,
        outNetwork: outNetwork,
      );
      return Ok(model.toEntity(inNetwork: inNetwork, outNetwork: outNetwork));
    } catch (error) {
      final failure = _mapFailure(
        error,
        inNetwork: inNetwork,
        outNetwork: outNetwork,
      );
      log.warning(
        '[OrderSwap] quote failed network=${network.persistenceCode} '
        'route=${inNetwork.name}->${outNetwork.name} '
        'failure=${failure.runtimeType}${_serverRequestId(error)}',
      );
      return Err(failure);
    }
  }

  @override
  Future<Result<OrderSwapRecord, SwapFailure>> createOrder({
    required BigInt amountSat,
    required bool isInAmountFixed,
    required OrderSwapNetwork inNetwork,
    required OrderSwapNetwork outNetwork,
    required String destinationAddress,
    required String? fallbackAddress,
    required OrderSwapPurpose purpose,
    required Network network,
    String? sourceWalletId,
    String? destinationWalletId,
    String? note,
    BigInt? quotedCounterpartAmountSat,
  }) async {
    if (_remote(network) == null) {
      log.warning(
        '[OrderSwap] create refused network=${network.persistenceCode} '
        'route=${inNetwork.name}->${outNetwork.name} purpose=${purpose.name}',
      );
      return const Err(SwapUnsupportedNetworkFailure());
    }
    final previousCreate = _createQueue;
    final createCompleted = Completer<void>();
    _createQueue = createCompleted.future;
    await previousCreate;
    try {
      return await _createOrderLocked(
        amountSat: amountSat,
        isInAmountFixed: isInAmountFixed,
        inNetwork: inNetwork,
        outNetwork: outNetwork,
        destinationAddress: destinationAddress,
        fallbackAddress: fallbackAddress,
        purpose: purpose,
        network: network,
        sourceWalletId: sourceWalletId,
        destinationWalletId: destinationWalletId,
        note: note,
        quotedCounterpartAmountSat: quotedCounterpartAmountSat,
      );
    } finally {
      createCompleted.complete();
    }
  }

  Future<Result<OrderSwapRecord, SwapFailure>> _createOrderLocked({
    required BigInt amountSat,
    required bool isInAmountFixed,
    required OrderSwapNetwork inNetwork,
    required OrderSwapNetwork outNetwork,
    required String destinationAddress,
    required String? fallbackAddress,
    required OrderSwapPurpose purpose,
    required Network network,
    String? sourceWalletId,
    String? destinationWalletId,
    String? note,
    BigInt? quotedCounterpartAmountSat,
  }) async {
    try {
      final activeStatuses = OrderSwapLocalStatus.values
          .where((status) => !status.isTerminal)
          .map((status) => status.name);
      final matchingRow = await _local.getMatchingActiveRequest(
        purpose: purpose.name,
        network: network,
        inNetwork: inNetwork.name,
        outNetwork: outNetwork.name,
        isInAmountFixed: isInAmountFixed,
        requestedAmountSat: amountSat.toInt(),
        destination: destinationAddress,
        sourceWalletId: sourceWalletId,
        activeStatuses: activeStatuses,
      );
      if (matchingRow != null) {
        final matching = matchingRow.toEntity();
        if (matching.localStatus == OrderSwapLocalStatus.creating) {
          return const Err(
            SwapCreationUnknownFailure(
              'A matching order has an unknown creation outcome',
            ),
          );
        }
        if (matching.localStatus == OrderSwapLocalStatus.creationUnknown) {
          try {
            final order = await _createServerOrder(
              record: matching,
              amountSat: amountSat,
              isInAmountFixed: isInAmountFixed,
              inNetwork: inNetwork,
              outNetwork: outNetwork,
              destinationAddress: destinationAddress,
              fallbackAddress: fallbackAddress,
            );
            final recovered = matching.withServerOrder(
              order,
              status: OrderSwapLocalStatus.awaitingUserConfirmation,
            );
            await _saveRecordLocked(recovered);
            return Ok(recovered);
          } catch (error) {
            if (error is ArgumentError) {
              await _saveRecordLocked(matching.markFailed());
              return Err(
                _mapFailure(
                  error,
                  inNetwork: inNetwork,
                  outNetwork: outNetwork,
                ),
              );
            }
            return const Err(
              SwapCreationUnknownFailure(
                'A matching order has an unknown creation outcome',
              ),
            );
          }
        }
        final deadline = matching.order?.confirmationDeadline;
        final canExpireLocally =
            matching.localStatus ==
                OrderSwapLocalStatus.awaitingUserConfirmation ||
            matching.localStatus == OrderSwapLocalStatus.preparingPayin ||
            matching.localStatus == OrderSwapLocalStatus.readyToBroadcast;
        if (canExpireLocally && deadline != null && !deadline.isAfter(_now())) {
          await _saveRecordLocked(
            matching.withServerOrder(
              matching.order!,
              status: OrderSwapLocalStatus.expired,
            ),
          );
        } else {
          return Ok(matching);
        }
      }
    } catch (error) {
      return Err(SwapStorageFailure(error.toString()));
    }

    var record = OrderSwapRecord(
      localId: _newLocalId(),
      requestId: _newRequestId(),
      purpose: purpose,
      network: network,
      inNetwork: inNetwork,
      outNetwork: outNetwork,
      isInAmountFixed: isInAmountFixed,
      requestedAmountSat: amountSat,
      sourceWalletId: sourceWalletId,
      destinationWalletId: destinationWalletId,
      destination: destinationAddress,
      fallback: fallbackAddress ?? destinationAddress,
      createdAt: _now(),
      localStatus: OrderSwapLocalStatus.creating,
      note: note,
      quotedCounterpartAmountSat: quotedCounterpartAmountSat,
    );

    try {
      await _saveRecordLocked(record);
    } catch (error) {
      return Err(SwapStorageFailure(error.toString()));
    }

    try {
      log.info(
        '[OrderSwap] create request requestId=${record.requestId} '
        'route=${inNetwork.name}->${outNetwork.name} purpose=${purpose.name}',
      );
      final order = await _createServerOrder(
        record: record,
        amountSat: amountSat,
        isInAmountFixed: isInAmountFixed,
        inNetwork: inNetwork,
        outNetwork: outNetwork,
        destinationAddress: destinationAddress,
        fallbackAddress: fallbackAddress,
      );
      final created = record.withServerOrder(
        order,
        status: OrderSwapLocalStatus.awaitingUserConfirmation,
      );
      await _saveRecordLocked(created);
      log.info(
        '[OrderSwap] create success requestId=${created.requestId} '
        'orderNumber=${order.orderNumber} '
        'orderId=${_shortOrderId(order.orderId)}',
      );
      return Ok(created);
    } catch (error) {
      log.warning(
        '[OrderSwap] create failed requestId=${record.requestId} '
        'failure=${error.runtimeType}'
        '${error is ExchangeRpcException ? ' apiCode=${error.apiCode}' : ''}'
        '${_serverRequestId(error)}',
      );
      if (_createOutcomeIsUnknown(error)) {
        try {
          await _saveRecordLocked(record.markCreationUnknown());
        } catch (storageError) {
          return Err(SwapStorageFailure(storageError.toString()));
        }
      } else if (error is ArgumentError) {
        try {
          await _saveRecordLocked(record.markFailed());
        } catch (storageError) {
          return Err(SwapStorageFailure(storageError.toString()));
        }
      } else {
        try {
          await _local.delete(record.network, record.localId);
        } catch (storageError) {
          return Err(SwapStorageFailure(storageError.toString()));
        }
      }
      return Err(
        _mapFailure(error, inNetwork: inNetwork, outNetwork: outNetwork),
      );
    }
  }

  Future<OrderSwap> _createServerOrder({
    required OrderSwapRecord record,
    required BigInt amountSat,
    required bool isInAmountFixed,
    required OrderSwapNetwork inNetwork,
    required OrderSwapNetwork outNetwork,
    required String destinationAddress,
    required String? fallbackAddress,
  }) async {
    final order = (await _requireRemote(record.network).createOrderSwap(
      requestId: record.requestId!,
      amountSat: amountSat,
      isInAmountFixed: isInAmountFixed,
      inNetwork: inNetwork,
      outNetwork: outNetwork,
      destinationAddress: destinationAddress,
      fallbackAddress: fallbackAddress,
    )).toEntity();
    return order;
  }

  @override
  Future<Result<OrderSwapRecord, SwapFailure>> refreshOrder(
    String localId,
  ) async {
    try {
      final resolved = await _resolveOrderById(localId);
      // Not final: Dart 3.14.0 AOT crashes on a switch-assigned final captured by a closure (dart-lang/sdk#64917).
      OrderSwapRecord record;
      switch (resolved) {
        case Ok(:final value):
          record = value;
        case Err(:final failure):
          return Err(failure);
      }
      if (_remote(record.network) == null) {
        log.warning(
          '[OrderSwap] refresh refused network=${record.network.persistenceCode}',
        );
        return const Err(SwapUnsupportedNetworkFailure());
      }
      final orderId = record.orderId;
      if (orderId == null) {
        return const Err(
          SwapOrderNotFoundFailure('Order has no server identifier'),
        );
      }
      final order = (await _requireRemote(
        record.network,
      ).getOrderSwapSummary(orderId)).toEntity();
      return await _withRecordLock(record.network, localId, () async {
        final latestRow = await _local.getByLocalId(record.network, localId);
        if (latestRow == null) {
          return const Err(SwapOrderNotFoundFailure('Local order not found'));
        }
        final latest = latestRow.toEntity();
        final refreshed = latest.withServerOrder(
          order,
          status: _updatedLocalStatus(latest, order),
          polledAt: _now(),
        );
        await _local.save(refreshed.toCompanion());
        return Ok(refreshed);
      });
    } catch (error) {
      return Err(_mapFailure(error));
    }
  }

  @override
  Future<Result<List<OrderSwapRecord>, SwapFailure>> getOrders({
    String? walletId,
  }) async {
    try {
      final rows = await _local.getAll(walletId: walletId);
      return Ok(rows.map((row) => row.toEntity()).toList(growable: false));
    } catch (error) {
      return Err(SwapStorageFailure(error.toString()));
    }
  }

  @override
  Future<Result<OrderSwapRecord, SwapFailure>> getOrder(String localId) async {
    try {
      return await _resolveOrderById(localId);
    } catch (error) {
      return Err(SwapStorageFailure(error.toString()));
    }
  }

  @override
  Future<Result<List<OrderSwapRecord>, SwapFailure>> getPendingOrders() async {
    try {
      final terminal = OrderSwapLocalStatus.values
          .where((status) => status.isTerminal)
          .map((status) => status.name)
          .toSet();
      // Non-terminal statuses are always pollable. Failed/expired orders
      // whose payin funds already moved must
      // keep being polled until the server confirms a truthful refunded or
      // completed outcome, so it is queried too and filtered by
      // `isPollable` below.
      final pendingNames = {
        ...OrderSwapLocalStatus.values
            .map((status) => status.name)
            .where((name) => !terminal.contains(name)),
        OrderSwapLocalStatus.failed.name,
        OrderSwapLocalStatus.expired.name,
      };
      final records = <OrderSwapRecord>[];
      for (final row in await _local.getByLocalStatuses(pendingNames)) {
        var record = row.toEntity();
        if (!record.isPollable) continue;
        if (record.localStatus == OrderSwapLocalStatus.creating &&
            _now().difference(record.createdAt) >= const Duration(minutes: 1)) {
          // `createOrder` may still be actively writing this very row (e.g.
          // a slow server response). Take the same per-record lock it uses
          // and re-read the row once inside it, so this mutation is
          // conditional on the row still being `creating` at that point
          // instead of blindly overwriting whatever `createOrder` just
          // wrote (lost-update race between the periodic poller and an
          // in-flight create). The lock and the re-read are scoped to the
          // row's own network: a local id shared with another network names a
          // different order.
          final maybeUpdated = await _withRecordLock(
            record.network,
            record.localId,
            () async {
              final latestRow = await _local.getByLocalId(
                record.network,
                record.localId,
              );
              final latest = latestRow?.toEntity();
              if (latest == null ||
                  latest.localStatus != OrderSwapLocalStatus.creating) {
                return latest;
              }
              final updated = latest.markCreationUnknown();
              await _local.save(updated.toCompanion());
              return updated;
            },
          );
          if (maybeUpdated == null) continue;
          record = maybeUpdated;
        }
        records.add(record);
      }
      return Ok(records);
    } catch (error) {
      return Err(SwapStorageFailure(error.toString()));
    }
  }

  @override
  Future<Result<List<OrderSwapRecord>, SwapFailure>> getOrdersAwaitingLabels({
    required OrderSwapPurpose purpose,
  }) async {
    try {
      final rows = await _local.getCompletedWithoutLabels(purpose.name);
      return Ok(rows.map((row) => row.toEntity()).toList(growable: false));
    } catch (error) {
      return Err(SwapStorageFailure(error.toString()));
    }
  }

  @override
  Future<Result<OrderSwapRecord, SwapFailure>> savePreparedPayin({
    required String localId,
    required String signedTransaction,
    required bool isPsbt,
  }) => _updateLocalRecord(localId, (record) {
    if (record.localStatus == OrderSwapLocalStatus.readyToBroadcast) {
      if (record.signedPayinTransaction == signedTransaction &&
          record.payinIsPsbt == isPsbt) {
        return record;
      }
      throw const _InvalidOrderSwapTransition(
        'A different signed payin is already prepared',
      );
    }
    if (record.localStatus != OrderSwapLocalStatus.awaitingUserConfirmation &&
        record.localStatus != OrderSwapLocalStatus.preparingPayin) {
      throw _InvalidOrderSwapTransition(
        'Cannot prepare a payin from ${record.localStatus.name}',
      );
    }
    return record.withPayinState(
      status: OrderSwapLocalStatus.readyToBroadcast,
      signedTransaction: signedTransaction,
      isPsbt: isPsbt,
    );
  });

  @override
  Future<Result<OrderSwapRecord, SwapFailure>> replacePreparedPayin({
    required String localId,
    required String signedTransaction,
    required bool isPsbt,
  }) => _updateLocalRecord(localId, (record) {
    if (record.localStatus != OrderSwapLocalStatus.readyToBroadcast) {
      throw _InvalidOrderSwapTransition(
        'Cannot replace a prepared payin from ${record.localStatus.name}',
      );
    }
    if (record.signedPayinTransaction == signedTransaction &&
        record.payinIsPsbt == isPsbt) {
      return record;
    }
    return record.withPayinState(
      status: OrderSwapLocalStatus.readyToBroadcast,
      signedTransaction: signedTransaction,
      isPsbt: isPsbt,
    );
  });

  @override
  Future<Result<OrderSwapRecord, SwapFailure>> markBroadcastUnknown(
    String localId, {
    bool requireReady = false,
  }) => _updateLocalRecord(localId, (record) {
    if (requireReady &&
        record.localStatus != OrderSwapLocalStatus.readyToBroadcast) {
      throw const _InvalidOrderSwapTransition('Payin was already submitted');
    }
    if (record.localStatus != OrderSwapLocalStatus.readyToBroadcast &&
        record.localStatus != OrderSwapLocalStatus.broadcastUnknown) {
      throw _InvalidOrderSwapTransition(
        'Cannot start a broadcast from ${record.localStatus.name}',
      );
    }
    if (!record.order!.confirmationDeadline.isAfter(_now())) {
      throw const _ExpiredOrderSwapTransition();
    }
    if (record.localStatus == OrderSwapLocalStatus.broadcastUnknown) {
      return record;
    }
    return record.withPayinState(status: OrderSwapLocalStatus.broadcastUnknown);
  });

  @override
  Future<Result<OrderSwapRecord, SwapFailure>> markPayinBroadcast({
    required String localId,
    required String transactionId,
  }) => _updateLocalRecord(localId, (record) {
    if (record.localStatus == OrderSwapLocalStatus.payinBroadcast &&
        record.localPayinTransactionId == transactionId) {
      return record;
    }
    if (record.localStatus != OrderSwapLocalStatus.broadcastUnknown &&
        record.localStatus != OrderSwapLocalStatus.payoutInProgress &&
        !record.localStatus.isTerminal) {
      throw _InvalidOrderSwapTransition(
        'Cannot complete a broadcast from ${record.localStatus.name}',
      );
    }
    return record.withPayinState(
      status: record.localStatus == OrderSwapLocalStatus.broadcastUnknown
          ? OrderSwapLocalStatus.payinBroadcast
          : record.localStatus,
      transactionId: transactionId,
    );
  });

  @override
  Future<Result<OrderSwapRecord, SwapFailure>> markLabelsApplied({
    required String localId,
    required DateTime appliedAt,
  }) => _updateLocalRecord(localId, (record) {
    if (record.labelsAppliedAt != null) return record;
    if (record.localStatus != OrderSwapLocalStatus.completed) {
      throw _InvalidOrderSwapTransition(
        'Cannot apply labels to ${record.localStatus.name}',
      );
    }
    return record.withLabelsAppliedAt(appliedAt.toUtc());
  });

  @override
  Stream<Result<OrderSwapRecord, SwapFailure>> watchOrder(
    String localId,
  ) async* {
    try {
      await for (final rows in _local.watchByLocalIdAnyNetwork(localId)) {
        if (rows.length == 1) {
          yield Ok(rows.first.toEntity());
          continue;
        }
        if (rows.length > 1) {
          log.warning(
            '[OrderSwap] watch refused reason=ambiguous_id_across_networks',
          );
        }
        // A watch emits no record until exactly one network holds the id. An
        // absent row stays a storage failure, and an id claimed by several
        // networks is never resolved to one of them.
        yield Err(
          SwapStorageFailure(
            rows.isEmpty ? 'Local order not found' : _ambiguousOrderIdMessage,
          ),
        );
      }
    } catch (error) {
      yield Err(SwapStorageFailure(error.toString()));
    }
  }

  Future<Result<OrderSwapRecord, SwapFailure>> _updateLocalRecord(
    String localId,
    OrderSwapRecord Function(OrderSwapRecord record) update,
  ) async {
    final Result<OrderSwapRecord, SwapFailure> resolved;
    try {
      resolved = await _resolveOrderById(localId);
    } catch (error) {
      // The resolution reads storage before the lock is taken: a failing read
      // is a typed failure here, never an exception escaping the command.
      return Err(SwapStorageFailure(error.toString()));
    }
    // Not final: Dart 3.14.0 AOT crashes on a switch-assigned final captured by a closure (dart-lang/sdk#64917).
    OrderSwapRecord record;
    switch (resolved) {
      case Ok(:final value):
        record = value;
      case Err(:final failure):
        return Err(failure);
    }
    // The record's own network is known now, so the mutation and the re-read
    // inside the lock can never touch the same local id on another network.
    return _withRecordLock(record.network, localId, () async {
      try {
        final latestRow = await _local.getByLocalId(record.network, localId);
        if (latestRow == null) {
          return const Err(SwapOrderNotFoundFailure('Local order not found'));
        }
        final updated = update(latestRow.toEntity());
        await _local.save(updated.toCompanion());
        return Ok(updated);
      } on _ExpiredOrderSwapTransition catch (error) {
        return Err(SwapOrderExpiredFailure(error.message));
      } on _InvalidOrderSwapTransition catch (error) {
        return Err(SwapInvalidStateFailure(error.message));
      } catch (error) {
        return Err(SwapStorageFailure(error.toString()));
      }
    });
  }

  /// Resolves an order that the caller names by its local id alone: the
  /// record of its network, or a not-found failure when no network holds it.
  /// An id claimed by several networks is refused, never resolved to the
  /// first row or to a default chain.
  Future<Result<OrderSwapRecord, SwapFailure>> _resolveOrderById(
    String localId,
  ) async => _resolveRows(await _local.getByLocalIdAnyNetwork(localId));

  Result<OrderSwapRecord, SwapFailure> _resolveRows(List<OrderSwapRow> rows) {
    if (rows.length > 1) {
      log.warning(
        '[OrderSwap] read refused reason=ambiguous_id_across_networks',
      );
      return const Err(SwapStorageFailure(_ambiguousOrderIdMessage));
    }
    if (rows.isEmpty) {
      return const Err(SwapOrderNotFoundFailure('Local order not found'));
    }
    return Ok(rows.first.toEntity());
  }

  /// Persists [record] while holding its per-record lock, so this write can
  /// never interleave with a concurrent [getPendingOrders] (or any other
  /// locked mutation) racing on the same `(network, localId)`.
  Future<void> _saveRecordLocked(OrderSwapRecord record) => _withRecordLock(
    record.network,
    record.localId,
    () => _local.save(record.toCompanion()),
  );

  /// Serializes writers per `(network, localId)`: a local id alone may name a
  /// different order on another network, which never needs to wait here.
  Future<T> _withRecordLock<T>(
    Network network,
    String localId,
    Future<T> Function() action,
  ) async {
    final key = '${network.persistenceCode}:$localId';
    final previous = _recordQueues[key] ?? Future<void>.value();
    final completed = Completer<void>();
    _recordQueues[key] = completed.future;
    await previous;
    try {
      return await action();
    } finally {
      completed.complete();
      if (identical(_recordQueues[key], completed.future)) {
        _recordQueues.remove(key);
      }
    }
  }

  bool _createOutcomeIsUnknown(Object error) =>
      error is! ExchangeRpcException &&
      error is! ExchangeRateLimitException &&
      error is! ExchangeAppUpdateRequiredException &&
      error is! ArgumentError;

  ExchangePublicApiDatasource? _remote(Network network) =>
      switch (_exchangeBackend(network)) {
        _ExchangeBackend.testnet => _testnetRemote,
        _ExchangeBackend.mainnet => _mainnetRemote,
        null => null,
      };

  /// Internal calls reach this only for a record whose network was already
  /// admitted; a network without a backend is a typed failure, never a
  /// fallback to another environment's endpoint.
  ExchangePublicApiDatasource _requireRemote(Network network) {
    final remote = _remote(network);
    if (remote == null) throw const UnsupportedNetworkException();
    return remote;
  }

  OrderSwapLocalStatus _updatedLocalStatus(
    OrderSwapRecord record,
    OrderSwap order,
  ) {
    final current = record.localStatus;
    // A funded failure or expiry can be provisional. Keep refreshing it
    // until the server confirms completion or refund.
    final canLeaveProvisional =
        (current == OrderSwapLocalStatus.failed ||
            current == OrderSwapLocalStatus.expired) &&
        record.hasFundsMoved;
    if (current.isTerminal && !canLeaveProvisional) return current;
    final orderStatus = order.orderStatus.trim().toLowerCase();
    final payoutStatus = order.payoutStatus.trim().toLowerCase();
    if (payoutStatus == 'completed') return OrderSwapLocalStatus.completed;
    if (payoutStatus == 'refunded') return OrderSwapLocalStatus.refunded;
    if (orderStatus == 'completed') return OrderSwapLocalStatus.completed;
    if (orderStatus == 'refunded') return OrderSwapLocalStatus.refunded;
    // Neither progress nor expiry proves that an uncertain broadcast did
    // not land. Keep its durable reservation until a final outcome arrives.
    if (current == OrderSwapLocalStatus.broadcastUnknown) return current;
    if (payoutStatus == 'failed' ||
        payoutStatus == 'rejected' ||
        payoutStatus == 'cancelled' ||
        payoutStatus == 'canceled') {
      return OrderSwapLocalStatus.failed;
    }
    if (orderStatus == 'expired' || orderStatus == 'payment deadline expired') {
      return OrderSwapLocalStatus.expired;
    }
    if (orderStatus == 'failed' ||
        orderStatus == 'rejected' ||
        orderStatus == 'cancelled' ||
        orderStatus == 'canceled') {
      return OrderSwapLocalStatus.failed;
    }
    if (order.payinStatus.toLowerCase() == 'completed') {
      return OrderSwapLocalStatus.payoutInProgress;
    }
    if ((current == OrderSwapLocalStatus.awaitingUserConfirmation ||
            current == OrderSwapLocalStatus.preparingPayin ||
            current == OrderSwapLocalStatus.readyToBroadcast) &&
        !order.confirmationDeadline.isAfter(_now())) {
      return OrderSwapLocalStatus.expired;
    }
    return current;
  }

  SwapFailure _mapFailure(
    Object error, {
    OrderSwapNetwork? inNetwork,
    OrderSwapNetwork? outNetwork,
  }) {
    if (error is UnsupportedNetworkException) {
      return const SwapUnsupportedNetworkFailure();
    }
    if (error is ArgumentError) {
      return SwapOrderMismatchFailure(error.message.toString());
    }
    if (error is ExchangeRateLimitException) {
      return SwapRateLimitedFailure(
        retryAfter: error.retryAfterSeconds == null
            ? null
            : Duration(seconds: error.retryAfterSeconds!),
      );
    }
    if (error is ExchangeAppUpdateRequiredException) {
      if (!_isAppUpdateRequired) {
        _isAppUpdateRequired = true;
        _appUpdateRequiredController.add(true);
      }
      return const SwapProviderFailure('App update required');
    }
    if (error is ExchangeTimeoutException) {
      return SwapTimeoutFailure(error.logMessage);
    }
    if (error is ExchangeNetworkException) {
      return SwapNetworkFailure(error.logMessage);
    }
    if (error is ExchangeRpcException) {
      return switch (error.apiCode) {
        'ERR_ORD_PO404' => SwapNoPaymentOptionFailure(
          inNetwork: inNetwork?.toPaymentNetwork,
          outNetwork: outNetwork?.toPaymentNetwork,
          logMessage: error.logMessage,
        ),
        'ERR_ORD_LMT001' => SwapAmountOutOfBoundsFailure(
          limitAmountSat: error.limit == null
              ? null
              : orderSwapAmountToSats(error.limit!),
          isMinimum: switch (error.limitOperator) {
            'greater than or equal' => true,
            'less than or equal' => false,
            _ => null,
          },
          logMessage: error.logMessage,
        ),
        'ERR_ORD_404' => SwapOrderNotFoundFailure(error.logMessage),
        'ERR_PROV_400' => SwapProviderFailure(error.logMessage),
        'ERR_API_400' ||
        'ERR_VALIDATION_ENUM' ||
        'ERR_VALIDATION_BOOLEAN' => SwapValidationFailure(
          field: error.field,
          logMessage: error.logMessage,
        ),
        _ => SwapUnexpectedFailure(error.logMessage),
      };
    }
    if (error is ExchangeResponseException || error is FormatException) {
      return SwapUnexpectedFailure(error.toString());
    }
    return SwapStorageFailure(error.toString());
  }
}

class _InvalidOrderSwapTransition implements Exception {
  final String message;

  const _InvalidOrderSwapTransition(this.message);
}

final class _ExpiredOrderSwapTransition extends _InvalidOrderSwapTransition {
  const _ExpiredOrderSwapTransition()
    : super('The swap confirmation deadline has passed');
}

DateTime _utcNow() => DateTime.now().toUtc();

/// The refusal reported when a caller names an order by an identifier that
/// more than one network claims. Never replaced by an arbitrary pick.
const _ambiguousOrderIdMessage = 'Order id exists on more than one network';

/// The Exchange backends this application can reach. Regtest and signet have
/// no configured Exchange endpoint, so an order swap on those networks is
/// refused before any request instead of being mapped onto mainnet or
/// testnet.
enum _ExchangeBackend { mainnet, testnet }

_ExchangeBackend? _exchangeBackend(Network network) => switch (network) {
  BitcoinNetwork.mainnet || LiquidNetwork.mainnet => _ExchangeBackend.mainnet,
  BitcoinNetwork.testnet || LiquidNetwork.testnet => _ExchangeBackend.testnet,
  BitcoinNetwork.regtest ||
  LiquidNetwork.regtest ||
  BitcoinNetwork.signet => null,
};

String _randomLocalId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
}

String _serverRequestId(Object error) =>
    error is ExchangeRpcException && error.requestId != null
    ? ' serverRequestId=${error.requestId}'
    : '';

String _shortOrderId(String orderId) =>
    orderId.substring(0, min(8, orderId.length));
