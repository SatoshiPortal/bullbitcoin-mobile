import 'package:transactions/src/domain/usecases/watch_transaction_reloads_usecase.dart';
import 'package:transactions/src/domain/usecases/watch_wallet_revisions_usecase.dart';

import 'dart:async';
import 'dart:collection';

import 'package:exchange/exchange.dart';
import 'package:swaps/swaps.dart';
import 'package:swaps/order_swaps.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/entities/transaction_history.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/domain/usecases/get_transactions_usecase.dart';
import 'package:transactions/src/domain/usecases/refresh_transaction_labels_usecase.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:bull_payjoin/bull_payjoin.dart';

part 'transactions_cubit.freezed.dart';
part 'transactions_state.dart';

class TransactionsCubit extends Cubit<TransactionsState> {
  TransactionsCubit({
    WatchWalletRevisionsUsecase? watchWalletRevisionsUsecase,
    WatchTransactionReloadsUsecase? watchTransactionReloadsUsecase,
    String? walletId,
    bool exchangeOnly = false,
    required this._getTransactionsUsecase,
    required this._refreshTransactionLabelsUsecase,
    required this._watchStartedWalletSyncsUsecase,
    required this._watchFinishedWalletSyncsUsecase,
  }) : super(
         TransactionsState(walletId: walletId, exchangeOnly: exchangeOnly),
       ) {
    if (walletId == null) {
      _revisionsSubscription = watchTransactionReloadsUsecase?.execute().listen(
        (update) {
          if (_closing) return;
          switch (update) {
            case TransactionHistoryUpdate.syncing:
              emit(state.copyWith(isSyncing: true));
            case TransactionHistoryUpdate.reload:
              _scheduleReload(debounce: false);
          }
        },
      );
      return;
    }
    _startedSyncSubscription = _watchStartedWalletSyncsUsecase
        .where((id) => id == walletId)
        .listen((_) {
          if (!_closing) emit(state.copyWith(isSyncing: true));
        });
    _revisionsSubscription = watchWalletRevisionsUsecase
        ?.execute(walletId: walletId)
        .listen((_) => _scheduleReload());
    _finishedSyncSubscription = _watchFinishedWalletSyncsUsecase
        .where((id) => id == walletId)
        .listen((_) => _scheduleReload());
  }

  final GetTransactionsUsecase _getTransactionsUsecase;
  final RefreshTransactionLabelsUsecase _refreshTransactionLabelsUsecase;
  final Stream<String> _watchStartedWalletSyncsUsecase;
  final Stream<String> _watchFinishedWalletSyncsUsecase;

  StreamSubscription? _startedSyncSubscription;
  StreamSubscription? _finishedSyncSubscription;
  StreamSubscription? _revisionsSubscription;
  StreamSubscription<Result<TransactionHistory, TransactionFailure>>?
  _historySubscription;
  Completer<void>? _historyDone;
  Timer? _debounceTimer;
  Future<void>? _loadFuture;
  bool _reloadPending = false;
  bool _closing = false;
  int _reloadDeferrals = 0;

  /// Bumped every time [loadTxs] replaces the list, so a [refreshLabels] that
  /// started from an older snapshot can tell it lost the race and drop its
  /// result instead of reinstating stale transactions.
  int _loadGeneration = 0;

  @override
  Future<void> close() async {
    _closing = true;
    _debounceTimer?.cancel();
    final cancellingHistory = _historySubscription?.cancel();
    final historyDone = _historyDone;
    if (historyDone != null && !historyDone.isCompleted) historyDone.complete();
    await _revisionsSubscription?.cancel();
    await Future.wait([
      cancellingHistory ?? Future.value(),
      _startedSyncSubscription?.cancel() ?? Future.value(),
      _finishedSyncSubscription?.cancel() ?? Future.value(),
    ]);
    return super.close();
  }

  /// Holds stream-triggered reads until the pull's full refresh has settled.
  void deferReloads() {
    _reloadDeferrals++;
    _debounceTimer?.cancel();
  }

  /// A read already active before the pull cannot satisfy its final reload.
  Future<void> resumeReloads() async {
    try {
      await _loadFuture;
    } finally {
      _reloadDeferrals--;
      if (_reloadDeferrals == 0) await loadTxs();
    }
  }

  Future<void> loadTxs() {
    _debounceTimer?.cancel();
    if (_closing) return Future.value();
    final active = _loadFuture;
    if (active != null) return active;
    if (_reloadDeferrals > 0) return Future.value();
    return _loadFuture = _loadUntilSettled().whenComplete(() {
      _loadFuture = null;
    });
  }

  Future<void> _loadUntilSettled() async {
    do {
      // Only invalidations received before this read are acknowledged here.
      _reloadPending = false;
      await _loadTxs();
    } while (_reloadPending && !_closing && _reloadDeferrals == 0);
  }

  Future<void> _loadTxs() async {
    emit(state.copyWith(isSyncing: true));

    if (state.transactions == null && state.walletId != null) {
      final local = await _getTransactionsUsecase.execute(
        walletId: state.walletId,
        exchangeOrdersMode: ExchangeOrdersMode.skip,
      );
      if (_closing) return;
      if (local case Ok(:final value)) {
        final isFinal = value.exchangeOrders is ExchangeOrdersNotOffered;
        final preview = state.copyWith(
          transactions: value.transactions,
          exchangeOrders: value.exchangeOrders,
          isSyncing: !isFinal,
          failure: null,
        );
        if (isFinal || value.transactions.isNotEmpty) {
          _loadGeneration++;
          emit(preview);
        }
        if (isFinal) return;
      }
    }
    if (_closing) return;
    final done = Completer<void>();
    _historyDone = done;
    final subscription = _getTransactionsUsecase
        .watch(walletId: state.walletId)
        .listen(
          (result) {
            if (_closing || done.isCompleted) return;
            switch (result) {
              case Ok(:final value):
                final isPreview =
                    value.exchangeOrders is ExchangeOrdersCached ||
                    value.exchangeOrders is ExchangeOrdersPartial;
                _loadGeneration++;
                emit(
                  state.copyWith(
                    transactions: value.transactions,
                    exchangeOrders: value.exchangeOrders,
                    isSyncing: isPreview,
                    failure: null,
                  ),
                );
                if (!isPreview && !done.isCompleted) done.complete();
              case Err(:final failure):
                emit(state.copyWith(failure: failure, isSyncing: false));
                if (!done.isCompleted) done.complete();
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!done.isCompleted) done.completeError(error, stackTrace);
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
        );
    _historySubscription = subscription;
    try {
      await done.future;
    } finally {
      _historyDone = null;
      _historySubscription = null;
      // Terminal delivery settles the load; detaching must not postpone it.
      unawaited(subscription.cancel());
    }
  }

  /// Re-reads the labels of the transactions already in state.
  Future<void> refreshLabels() async {
    final transactions = state.transactions;
    if (transactions == null || transactions.isEmpty) return;

    final generation = _loadGeneration;
    final refreshed = await _refreshTransactionLabelsUsecase.execute(
      transactions,
    );
    if (_closing ||
        // A load landed while we were reading; its transactions are newer and
        // carry freshly read labels anyway.
        _loadGeneration != generation ||
        // Identical when no label changed.
        identical(refreshed, transactions)) {
      return;
    }

    emit(state.copyWith(transactions: refreshed));
  }

  void setFilters(Set<TransactionsFilter> filters) {
    final available = state.availableFilters.toSet();
    if (!filters.every(available.contains)) return;
    final normalized =
        filters.isEmpty || filters.contains(TransactionsFilter.all)
        ? const <TransactionsFilter>{}
        : Set<TransactionsFilter>.unmodifiable(filters);
    if (_sameFilters(normalized, state.filters)) return;
    emit(state.copyWith(filters: normalized));
  }

  void toggleFilter(TransactionsFilter filter) {
    if (!state.availableFilters.contains(filter)) return;
    if (filter == TransactionsFilter.all) {
      resetFilters();
      return;
    }
    final next = Set<TransactionsFilter>.of(state.filters);
    if (!next.add(filter)) {
      next.remove(filter);
    }
    setFilters(next);
  }

  void resetFilters() => setFilters(const {});

  static bool _sameFilters(
    Set<TransactionsFilter> a,
    Set<TransactionsFilter> b,
  ) => a.length == b.length && a.containsAll(b);

  void _scheduleReload({bool debounce = true}) {
    if (_closing) return;
    _reloadPending = true;
    _debounceTimer?.cancel();
    if (_reloadDeferrals > 0 || _loadFuture != null) return;
    if (debounce) {
      _debounceTimer = Timer(const Duration(seconds: 3), loadTxs);
    } else {
      unawaited(loadTxs());
    }
  }
}
