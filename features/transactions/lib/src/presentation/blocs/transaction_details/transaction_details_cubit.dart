import 'dart:async';

import 'package:clock/clock.dart';
import 'package:exchange/exchange.dart';
import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:transactions/src/domain/entities/wallet_transaction.dart';
import 'package:transactions/src/domain/usecases/get_wallet_transaction_usecase.dart';
import 'package:transactions/src/domain/usecases/resolve_swap_settlement_usecase.dart';
import 'package:transactions/src/domain/usecases/retry_payjoin_proposal_usecase.dart';
import 'package:transactions/src/domain/usecases/watch_wallet_transaction_by_tx_id_usecase.dart';
import 'package:labels/labels.dart' show Label, LabelSystem;
import 'package:swaps/order_swaps.dart';
import 'package:transactions/src/domain/usecases/broadcast_original_transaction_usecase.dart';
import 'package:transactions/src/domain/usecases/cancel_transaction_order_usecase.dart';
import 'package:transactions/src/domain/usecases/refresh_transaction_order_usecase.dart';
import 'package:transactions/src/domain/usecases/delete_transaction_note_usecase.dart';
import 'package:transactions/src/domain/usecases/get_payjoin_by_id_usecase.dart';
import 'package:transactions/src/domain/usecases/get_payjoin_by_tx_id_usecase.dart';
import 'package:transactions/src/domain/usecases/get_transaction_note_suggestions_usecase.dart';
import 'package:transactions/src/domain/usecases/get_transaction_order_swap_usecase.dart';
import 'package:transactions/src/domain/usecases/get_transaction_order_usecase.dart';
import 'package:transactions/src/domain/usecases/get_transaction_swap_usecase.dart';
import 'package:transactions/src/domain/usecases/get_transaction_wallet_usecase.dart';
import 'package:transactions/src/domain/usecases/get_transactions_by_tx_id_usecase.dart';
import 'package:transactions/src/domain/usecases/save_transaction_note_usecase.dart';
import 'package:transactions/src/domain/usecases/watch_payjoin_usecase.dart';
import 'package:transactions/src/domain/usecases/wait_for_payjoin_storage_usecase.dart';
import 'package:transactions/src/domain/usecases/watch_transaction_order_swap_usecase.dart';
import 'package:transactions/src/domain/usecases/watch_transaction_swap_usecase.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'transaction_details_cubit.freezed.dart';
part 'transaction_details_state.dart';

class TransactionDetailsCubit extends Cubit<TransactionDetailsState> {
  TransactionDetailsCubit({
    required this._getTransactionWalletUsecase,
    required this._getTransactionsByTxIdUsecase,
    required this._getWalletTransactionUsecase,
    required this._getTransactionOrderSwapUsecase,
    required this._watchWalletTransactionByTxIdUsecase,
    required this._getTransactionSwapUsecase,
    required this._getPayjoinByIdUsecase,
    required this._getPayjoinByTxIdUsecase,
    required this._waitForPayjoinStorageUsecase,
    required this._getTransactionOrderUsecase,
    required this._refreshTransactionOrderUsecase,
    required this._cancelTransactionOrderUsecase,
    required this._watchTransactionSwapUsecase,
    required this._watchPayjoinUsecase,
    required this._watchTransactionOrderSwapUsecase,
    required this._saveTransactionNoteUsecase,
    required this._deleteTransactionNoteUsecase,
    required this._getTransactionNoteSuggestionsUsecase,
    required this._broadcastOriginalTransactionUsecase,
    required this._retryPayjoinProposalUsecase,
    required this._retrySwapUsecase,
    this._currentExchangeSession,
  }) : super(const TransactionDetailsState());

  final GetTransactionWalletUsecase _getTransactionWalletUsecase;
  final GetTransactionsByTxIdUsecase _getTransactionsByTxIdUsecase;
  final GetWalletTransactionUsecase _getWalletTransactionUsecase;
  late final _resolveSwapSettlement = ResolveSwapSettlementUsecase(
    _getWalletTransactionUsecase,
  );
  final GetTransactionOrderSwapUsecase _getTransactionOrderSwapUsecase;
  final WatchWalletTransactionByTxIdUsecase
  _watchWalletTransactionByTxIdUsecase;
  final GetTransactionSwapUsecase _getTransactionSwapUsecase;
  final GetPayjoinByIdUsecase _getPayjoinByIdUsecase;
  final GetPayjoinByTxIdUsecase _getPayjoinByTxIdUsecase;
  final WaitForPayjoinStorageUsecase _waitForPayjoinStorageUsecase;
  final GetTransactionOrderUsecase _getTransactionOrderUsecase;
  final RefreshTransactionOrderUsecase _refreshTransactionOrderUsecase;
  final CancelTransactionOrderUsecase _cancelTransactionOrderUsecase;
  final WatchTransactionSwapUsecase _watchTransactionSwapUsecase;
  final WatchPayjoinUsecase _watchPayjoinUsecase;
  final WatchTransactionOrderSwapUsecase _watchTransactionOrderSwapUsecase;
  final SaveTransactionNoteUsecase _saveTransactionNoteUsecase;
  final DeleteTransactionNoteUsecase _deleteTransactionNoteUsecase;
  final GetTransactionNoteSuggestionsUsecase
  _getTransactionNoteSuggestionsUsecase;
  final BroadcastOriginalTransactionUsecase
  _broadcastOriginalTransactionUsecase;
  final RetryPayjoinProposalUsecase _retryPayjoinProposalUsecase;
  final RetrySwapUsecase _retrySwapUsecase;
  final ExchangeSession? Function()? _currentExchangeSession;

  /// The load that populated this cubit, so [refresh] can re-run it whichever
  /// init path the screen used. Orders only load once (they have no watcher),
  /// which is why the screen needs a way to ask for fresh data.
  Future<void> Function()? _reload;

  StreamSubscription? _walletTransactionSubscription;
  StreamSubscription? _swapSubscription;
  StreamSubscription? _payjoinSubscription;
  StreamSubscription? _payjoinTxSubscription;
  StreamSubscription? _payjoinOriginalTxSubscription;
  StreamSubscription? _orderSwapSubscription;
  String? _watchedOrderSwapTransactionId;
  WalletTransaction? _pendingOrderSwapWalletTransaction;
  int _orderSwapTransactionWatchGeneration = 0;

  // Bumped by every init entry point. A post-await subscription only installs
  // while its generation is still current and the cubit is open.
  int _initGeneration = 0;
  int _walletLoadGeneration = 0;
  int _orderLoadGeneration = 0;
  String? _seededOrderId;
  ExchangeSession? _orderSession;
  String? _watchedSwapId;

  bool _superseded(int generation) => isClosed || generation != _initGeneration;

  // The payjoin id _payjoinSubscription is currently listening to on the
  // by-wallet-tx path, so reloads triggered by its own events don't
  // needlessly cancel and re-create the same subscription.
  String? _watchedPayjoinId;

  /// The order on screen is read once just after its deadline, which the
  /// status page would otherwise only learn of on its next load.
  Timer? _deadlineTimer;

  /// The deadline [_deadlineTimer] was set for, so each is read only once.
  ({String orderId, DateTime deadline})? _deadlineRead;

  /// How long after a deadline the exchange is given to mark the order
  /// expired.
  static const deadlineGrace = Duration(seconds: 5);

  @override
  void onChange(Change<TransactionDetailsState> change) {
    super.onChange(change);
    final order = change.nextState.transaction?.order;
    if (order != change.currentState.transaction?.order) _readAtDeadline(order);
  }

  /// An order waiting for its payment offers to review it until its deadline,
  /// and a new price after. Nothing is polled: the order is read once, just
  /// after the deadline, so its page moves on by itself.
  void _readAtDeadline(Order? order) {
    final deadline = order?.confirmationDeadline;
    if (order == null ||
        deadline == null ||
        order.orderStatus.isTerminal ||
        !switch (order.payinStatus) {
          OrderPayinStatus.notStarted ||
          OrderPayinStatus.awaitingPayment => true,
          _ => false,
        }) {
      _deadlineTimer?.cancel();
      _deadlineTimer = null;
      return;
    }
    final key = (orderId: order.orderId, deadline: deadline);
    if (_deadlineRead == key) return;
    _deadlineRead = key;
    _deadlineTimer?.cancel();
    final wait = deadline.difference(clock.now()) + deadlineGrace;
    _deadlineTimer = Timer(wait.isNegative ? Duration.zero : wait, () {
      if (!isClosed) unawaited(refresh());
    });
  }

  @override
  Future<void> close() async {
    _initGeneration++;
    _deadlineTimer?.cancel();
    await Future.wait([
      _walletTransactionSubscription?.cancel() ?? Future.value(),
      _swapSubscription?.cancel() ?? Future.value(),
      _payjoinSubscription?.cancel() ?? Future.value(),
      _payjoinTxSubscription?.cancel() ?? Future.value(),
      _payjoinOriginalTxSubscription?.cancel() ?? Future.value(),
      _orderSwapSubscription?.cancel() ?? Future.value(),
    ]);
    return super.close();
  }

  /// Re-runs the load that populated the details, for pull-to-refresh and for
  /// retrying after a failed load.
  Future<void> refresh() async {
    final reload = _reload;
    if (reload == null) return;

    if (state.failure != null) {
      emit(state.copyWith(failure: null));
    }
    await reload();
  }

  Future<void> initByWalletTxId(String txId, {required String walletId}) async {
    // Keep the reload of whichever init the screen started with: an order that
    // resolves to a wallet tx delegates here, and reloading the wallet tx also
    // refetches the order.
    _reload ??= () => _loadDetailsByWalletTxId(txId, walletId: walletId);
    final generation = ++_initGeneration;

    // An order-id entry whose order only later gains a transactionId re-enters
    // here on every refresh, so drop the previous watcher instead of leaking a
    // live one that keeps fetching per wallet-tx event.
    await _walletTransactionSubscription?.cancel();
    if (_superseded(generation)) return;

    // Start monitoring the wallet transaction for updates.
    _walletTransactionSubscription = _watchWalletTransactionByTxIdUsecase
        .execute(txId: txId, walletId: walletId)
        .listen((_) => _loadDetailsByWalletTxId(txId, walletId: walletId));

    // Load the initial details of the transaction.
    await _loadDetailsByWalletTxId(txId, walletId: walletId);
    if (_superseded(generation)) return;

    // Boltz updates must reach the screen whichever way it was opened: watch
    // the swap this transaction resolved to, as the swap-id entry does.
    final swap = state.transaction?.swap;
    if (swap != null && _watchedSwapId != swap.id) {
      _watchedSwapId = swap.id;
      final previous = _swapSubscription;
      _swapSubscription = null;
      await previous?.cancel();
      if (_superseded(generation)) return;
      _swapSubscription = _watchTransactionSwapUsecase.execute(swap.id).listen((
        result,
      ) {
        if (isClosed) return;
        switch (result) {
          case Ok():
            unawaited(_loadDetailsByWalletTxId(txId, walletId: walletId));
          case Err(:final failure):
            _onWatchFailure(failure, 'swap watch');
        }
      });
    }

    final orderSwap = state.transaction?.orderSwap;
    if (orderSwap != null) {
      final previous = _orderSwapSubscription;
      _orderSwapSubscription = null;
      await previous?.cancel();
      if (_superseded(generation)) return;
      _orderSwapSubscription = _watchTransactionOrderSwapUsecase
          .execute(orderSwap.localId)
          .listen((result) {
            if (isClosed) return;
            switch (result) {
              case Ok():
                _loadDetailsByWalletTxId(txId, walletId: walletId);
              case Err(:final failure):
                _onWatchFailure(failure, 'order swap watch');
            }
          });
    }
  }

  Future<void> initByOrderSwapLocalId(String localId) async {
    _reload = () => _loadDetailsByOrderSwapLocalId(localId);
    final generation = ++_initGeneration;
    await _loadDetailsByOrderSwapLocalId(localId);
    if (_superseded(generation)) return;
    await _orderSwapSubscription?.cancel();
    if (_superseded(generation)) return;
    _orderSwapSubscription = _watchTransactionOrderSwapUsecase
        .execute(localId)
        .listen((result) {
          if (isClosed) return;
          switch (result) {
            case Ok(:final value):
              unawaited(_handleOrderSwapUpdate(value));
            case Err(:final failure):
              _onWatchFailure(failure, 'order swap watch');
          }
        });
  }

  Future<void> _handleOrderSwapUpdate(OrderSwapRecord orderSwap) async {
    if (isClosed) return;
    final transaction = state.transaction;
    if (transaction?.orderSwap?.localId != orderSwap.localId) {
      await _loadDetailsByOrderSwapLocalId(orderSwap.localId);
      await _watchOrderSwapWalletTransaction(state.transaction?.orderSwap);
      return;
    }
    final walletTransaction = transaction?.walletTransaction;
    final canonicalTransactionChanged =
        walletTransaction != null &&
        walletTransaction.txId != orderSwap.canonicalWalletTransactionId;
    emit(
      state.copyWith(
        transaction: transaction!.copyWith(
          walletTransaction: canonicalTransactionChanged
              ? null
              : walletTransaction,
          orderSwap: orderSwap,
        ),
        swapCounterpartTxId: orderSwap.counterpartTransactionId,
      ),
    );
    await _watchOrderSwapWalletTransaction(orderSwap);
  }

  Future<void> _watchOrderSwapWalletTransaction(
    OrderSwapRecord? orderSwap,
  ) async {
    final transactionId = orderSwap?.canonicalWalletTransactionId;
    final walletId = orderSwap?.canonicalWalletId;
    if (transactionId == null || walletId == null) return;
    if (_watchedOrderSwapTransactionId == transactionId) return;
    final generation = ++_orderSwapTransactionWatchGeneration;
    _pendingOrderSwapWalletTransaction = null;
    await _walletTransactionSubscription?.cancel();
    if (isClosed || generation != _orderSwapTransactionWatchGeneration) return;
    _walletTransactionSubscription = _watchWalletTransactionByTxIdUsecase
        .execute(txId: transactionId, walletId: walletId)
        .listen(
          (walletTransaction) {
            if (isClosed) return;
            final latestOrderSwap = state.transaction?.orderSwap;
            if (latestOrderSwap == null) {
              _pendingOrderSwapWalletTransaction = walletTransaction;
              return;
            }
            if (latestOrderSwap.canonicalWalletTransactionId != transactionId) {
              return;
            }
            emit(
              state.copyWith(
                transaction: state.transaction?.copyWith(
                  walletTransaction: walletTransaction,
                ),
              ),
            );
          },
          // A dead watcher degrades the screen to its last loaded state
          // rather than failing it, so it is logged and not surfaced.
          onError: (_) {
            if (_watchedOrderSwapTransactionId == transactionId) {
              _watchedOrderSwapTransactionId = null;
            }
            log.warning('Order swap wallet transaction watcher failed');
          },
        );
    _watchedOrderSwapTransactionId = transactionId;
  }

  Future<void> _loadDetailsByOrderSwapLocalId(String localId) async {
    final OrderSwapRecord orderSwap;
    switch (await _getTransactionOrderSwapUsecase.execute(localId)) {
      case Ok(:final value):
        orderSwap = value;
      case Err(:final failure):
        if (isClosed) return;
        emit(state.copyWith(failure: failure));
        return;
    }

    await _watchOrderSwapWalletTransaction(orderSwap);
    await _loadOrderSwapDetails(orderSwap);
  }

  Future<void> _loadOrderSwapDetails(OrderSwapRecord orderSwap) async {
    final walletId = orderSwap.canonicalWalletId;
    if (walletId == null) {
      if (isClosed) return;
      emit(state.copyWith(failure: const TransactionNotFoundFailure()));
      return;
    }
    final counterpartWalletId = orderSwap.sourceWalletId == walletId
        ? orderSwap.destinationWalletId
        : orderSwap.sourceWalletId;
    final transactionId = orderSwap.canonicalWalletTransactionId;
    // Every leg returns a Result, so `.wait` can no longer throw a
    // ParallelWaitError: a failed leg is inspected below like any other value.
    final (
      walletResult,
      counterpartWalletResult,
      walletTransactionResult,
    ) = await (
      _getTransactionWalletUsecase.execute(walletId),
      counterpartWalletId == null
          ? Future.value(
              const Ok<WalletRegistration?, TransactionFailure>(null),
            )
          : _getTransactionWalletUsecase.execute(counterpartWalletId),
      transactionId == null
          ? Future.value(const Ok<WalletTransaction?, TransactionFailure>(null))
          : _getWalletTransactionUsecase.execute(
              txId: transactionId,
              walletId: walletId,
            ),
    ).wait;

    final WalletRegistration? wallet;
    switch (walletResult) {
      case Ok(:final value):
        wallet = value;
      case Err(:final failure):
        if (isClosed) return;
        emit(state.copyWith(failure: failure));
        return;
    }
    // The counterpart wallet is decoration on this screen: a failed read
    // hides one row instead of failing the whole transaction.
    final counterpartWallet = switch (counterpartWalletResult) {
      Ok(:final value) => value,
      Err() => null,
    };

    final loadedWalletTransaction = switch (walletTransactionResult) {
      Ok(:final value) => value,
      Err() => () {
        log.warning('Order swap wallet transaction lookup failed');
        return null;
      }(),
    };
    final pendingWalletTransaction = _pendingOrderSwapWalletTransaction;
    _pendingOrderSwapWalletTransaction = null;
    final matchingPendingWalletTransaction =
        pendingWalletTransaction?.txId == transactionId &&
            pendingWalletTransaction?.walletId == walletId
        ? pendingWalletTransaction
        : null;
    final walletTransaction =
        matchingPendingWalletTransaction ?? loadedWalletTransaction;
    if (isClosed) return;
    emit(
      state.copyWith(
        transaction: Transaction(
          walletTransaction: walletTransaction,
          orderSwap: orderSwap,
        ),
        wallet: wallet,
        counterpartWallet: counterpartWallet,
        swapCounterpartTxId: orderSwap.counterpartTransactionId,
        failure: null,
      ),
    );
  }

  Future<void> _loadDetailsByWalletTxId(
    String txId, {
    required String walletId,
  }) async {
    final generation = ++_walletLoadGeneration;
    final session = _currentExchangeSession?.call();
    bool stale() => isClosed || generation != _walletLoadGeneration;
    final List<Transaction> transactionsWithTxId;
    switch (await _getTransactionsByTxIdUsecase.execute(txId)) {
      case Ok(:final value):
        if (stale()) return;
        transactionsWithTxId = [...value];
      case Err(:final failure):
        if (stale()) return;
        emit(state.copyWith(failure: failure));
        return;
    }

    final transaction = transactionsWithTxId
        .where((tx) => tx.walletId == walletId)
        .firstOrNull;
    if (transaction == null) {
      if (stale()) return;
      emit(state.copyWith(failure: const TransactionNotFoundFailure()));
      return;
    }

    final WalletRegistration? wallet;
    switch (await _getTransactionWalletUsecase.execute(walletId)) {
      case Ok(:final value):
        if (stale()) return;
        wallet = value;
      case Err(:final failure):
        if (stale()) return;
        emit(state.copyWith(failure: failure));
        return;
    }

    WalletRegistration? counterpartWallet;
    final swap = transaction.swap;
    String? swapCounterpartTxId;
    // Retain only transactions that are not the same wallet and
    // have the opposite isIncoming value.
    // This is to find the counterpart wallet for the transaction.
    transactionsWithTxId.retainWhere(
      (t) => t.walletId != walletId && t.isIncoming != transaction.isIncoming,
    );
    if (transactionsWithTxId.isNotEmpty) {
      // If a transaction is found, get the wallet for it.
      counterpartWallet = await _walletOrNull(
        transactionsWithTxId.first.walletId,
      );
    } else if (swap is ChainSwap) {
      swapCounterpartTxId = walletId == swap.sendWalletId
          ? swap.receiveTxId
          : swap.sendTxId;
      final counterpartWalletId = walletId == swap.sendWalletId
          ? swap.receiveWalletId
          : swap.sendWalletId;
      if (counterpartWalletId != null) {
        counterpartWallet = await _walletOrNull(counterpartWalletId);
      }
    }

    final (
      claimSat: swapClaimedAmountSat,
      refund: swapRefundTransaction,
    ) = await _resolveSwapSettlement.execute(
      swap,
      linked: transaction.walletTransaction,
    );
    if (stale()) return;
    final current = state.transaction;
    final currentSession = _currentExchangeSession?.call();
    final freshOrder = session == currentSession ? transaction.order : null;
    final pinnedOrder = current?.order;
    final pinnedWallet = current?.walletTransaction;
    final sameTransaction =
        (current?.txId == txId || pinnedOrder?.payjoin?.txid == txId) &&
        (pinnedWallet == null || pinnedWallet.walletId == walletId);
    final keepPinned =
        freshOrder == null &&
        pinnedOrder != null &&
        sameTransaction &&
        session != null &&
        session == currentSession &&
        _orderSession == session;
    final order = freshOrder ?? (keepPinned ? pinnedOrder : null);
    _orderSession = order == null ? null : session;
    emit(
      state.copyWith(
        transaction: transaction.copyWith(order: order),
        orderDetailsStatus: freshOrder != null
            ? OrderDetailsStatus.complete
            : keepPinned
            ? state.orderDetailsStatus
            : OrderDetailsStatus.notRequested,
        wallet: wallet,
        counterpartWallet: counterpartWallet,
        swapCounterpartTxId: swapCounterpartTxId,
        swapClaimedAmountSat:
            swapClaimedAmountSat ?? swapRefundTransaction?.amountSat,
        swapRefundTransaction: swapRefundTransaction,
        // A load that succeeded clears whatever failed before it, so a stale
        // failure cannot linger under an inline renderer after a
        // watcher-driven reload has moved the session forward.
        failure: null,
      ),
    );
    // If this transaction belongs to a payjoin session, keep the details
    // live on payjoin events too — not just on wallet syncs. The session's
    // terminal transitions (fallback broadcast, completion on broadcast)
    // happen in the payjoin repository long after this screen was opened,
    // and without this the screen only refreshed on the next wallet sync
    // (observed live: a stale "Send without payjoin" button lingering for
    // ~a minute after the fallback had already broadcast the original).
    final payjoin = transaction.payjoin;
    if (payjoin != null) {
      _watchPayjoinForWalletTx(
        payjoinId: payjoin.id,
        txId: txId,
        walletId: walletId,
        network: payjoin.network,
      );
    }
  }

  /// Nudges the wallet to pull in a just-broadcast transaction. Fire and
  /// forget: the watchers resolve the screen either way, so a failed sync is
  /// logged and never surfaced.
  Future<void> _syncWallet(String walletId) async {
    final result = await _getTransactionWalletUsecase.execute(
      walletId,
      sync: true,
    );
    if (result case Err(:final failure)) {
      log.warning('Failed to sync wallet: ${failure.logMessage}');
    }
  }

  /// Best-effort wallet read, for the wallets that only decorate a screen
  /// whose transaction already loaded — a failure hides a row instead of
  /// replacing correct data with an error.
  Future<WalletRegistration?> _walletOrNull(String walletId) async {
    return switch (await _getTransactionWalletUsecase.execute(walletId)) {
      Ok(:final value) => value,
      Err() => null,
    };
  }

  /// Reloads the by-wallet-tx details whenever the given payjoin session
  /// emits an update. Payjoin state lives in the local database, so the
  /// reload is instant — the manual-broadcast button and the payjoin status
  /// row react the moment the repository resolves the session instead of
  /// waiting for a wallet sync to trigger the transaction watcher.
  ///
  /// On a terminal event (aborted/completed/expired) a targeted sync of this
  /// wallet is also fired when the broadcast transaction isn't visible as a
  /// wallet transaction yet, so the screen swaps from payjoin-only data to
  /// the real transaction promptly instead of at the next scheduled sync.
  void _watchPayjoinForWalletTx({
    required String payjoinId,
    required String txId,
    required String walletId,
    required BitcoinNetwork network,
  }) {
    if (_watchedPayjoinId == payjoinId) return;
    _watchedPayjoinId = payjoinId;
    unawaited(_payjoinSubscription?.cancel());
    _payjoinSubscription = _watchPayjoinUsecase
        .execute(ids: [payjoinId], network: network)
        .listen((result) async {
          // The payjoin repository's timers outlive this cubit; an event can
          // arrive after close() (see ReceiveBloc/SendCubit's identical guard).
          if (isClosed) return;
          final PayjoinSession payjoin;
          switch (result) {
            case Ok(:final value):
              payjoin = value;
            case Err(:final failure):
              _onWatchFailure(failure, 'payjoin watch');
              return;
          }
          await _loadDetailsByWalletTxId(txId, walletId: walletId);
          if (isClosed) return;
          if (!payjoin.isOngoing &&
              state.transaction?.walletTransaction == null) {
            unawaited(_syncWallet(walletId));
          }
        });
  }

  Future<void> initBySwapId(String swapId, {required String walletId}) async {
    final generation = ++_initGeneration;
    _watchedSwapId = swapId;
    await _swapSubscription?.cancel();
    if (_superseded(generation)) return;
    _swapSubscription = _watchTransactionSwapUsecase.execute(swapId).listen((
      result,
    ) {
      if (isClosed) return;
      switch (result) {
        case Ok():
          unawaited(_loadDetailsBySwapId(swapId, walletId: walletId));
        case Err(:final failure):
          _onWatchFailure(failure, 'swap watch');
      }
    });

    // Load the initial details of the swap.
    await _loadDetailsBySwapId(swapId, walletId: walletId);
    if (_superseded(generation)) return;

    // Only when the swap didn't resolve to a wallet tx, which sets its own
    // reload without re-subscribing the watchers.
    _reload ??= () => _loadDetailsBySwapId(swapId, walletId: walletId);
  }

  Future<void> _loadDetailsBySwapId(
    String swapId, {
    required String walletId,
  }) async {
    final generation = _initGeneration;
    final Swap swap;
    switch (await _getTransactionSwapUsecase.execute(swapId)) {
      case Ok(:final value):
        swap = value;
      case Err(:final failure):
        if (isClosed) return;
        emit(state.copyWith(failure: failure));
        return;
    }

    final String? txId;
    if (swap is ChainSwap) {
      // For chain swaps, we need to get the transaction ID based on the wallet
      // ID, since we need to show the transaction from the correct
      // perspective/direction.
      txId = walletId == swap.sendWalletId ? swap.sendTxId : swap.receiveTxId;
    } else {
      // For other swaps, we can use the swap's transaction ID directly.
      txId = swap.txId;
    }

    if (txId != null) {
      // The swap resolved to its wallet transaction, which now owns the
      // screen. Keep following the swap, retargeted to reload that
      // transaction: the claim (settlement) transaction only shows up on the
      // swap later, and the status view needs it to confirm the payment.
      final resolvedTxId = txId;
      if (_superseded(generation)) return;
      final previous = _swapSubscription;
      _swapSubscription = null;
      await previous?.cancel();
      if (_superseded(generation)) return;
      _watchedSwapId = swapId;
      _swapSubscription = _watchTransactionSwapUsecase.execute(swapId).listen((
        result,
      ) {
        if (isClosed) return;
        switch (result) {
          case Ok():
            unawaited(
              _loadDetailsByWalletTxId(resolvedTxId, walletId: walletId),
            );
          case Err(:final failure):
            _onWatchFailure(failure, 'swap watch');
        }
      });
      await initByWalletTxId(txId, walletId: walletId);
      return;
    }

    final WalletRegistration? wallet;
    switch (await _getTransactionWalletUsecase.execute(walletId)) {
      case Ok(:final value):
        wallet = value;
      case Err(:final failure):
        if (isClosed) return;
        emit(state.copyWith(failure: failure));
        return;
    }

    WalletRegistration? counterpartWallet;
    String? swapCounterpartTxId;
    if (swap is ChainSwap) {
      swapCounterpartTxId = walletId == swap.sendWalletId
          ? swap.receiveTxId
          : swap.sendTxId;
      final counterpartWalletId = walletId == swap.sendWalletId
          ? swap.receiveWalletId
          : swap.sendWalletId;
      if (counterpartWalletId != null) {
        counterpartWallet = await _walletOrNull(counterpartWalletId);
      }
    }

    final (claimSat: swapClaimedAmountSat, refund: swapRefundTransaction) =
        await _resolveSwapSettlement.execute(swap);
    if (_superseded(generation)) return;
    emit(
      state.copyWith(
        transaction: Transaction(swap: swap),
        wallet: wallet,
        counterpartWallet: counterpartWallet,
        swapCounterpartTxId: swapCounterpartTxId,
        swapRefundTransaction: swapRefundTransaction,
        swapClaimedAmountSat:
            swapClaimedAmountSat ?? swapRefundTransaction?.amountSat,
        // See _loadDetailsByWalletTxId: a successful load clears the failure.
        failure: null,
      ),
    );
  }

  Future<void> initByPayjoinId(String payjoinId) async {
    // Keep manual refresh available even when the initial read fails before a
    // network-scoped watcher can be armed.
    _reload ??= () => initByPayjoinId(payjoinId);
    final generation = ++_initGeneration;
    await _waitForPayjoinStorageUsecase.execute();
    if (_superseded(generation)) return;
    // Cancel any prior subscription (a re-entry, or one armed by the
    //  by-wallet-tx path) before replacing it — otherwise the old listener
    //  leaks and keeps firing duplicate _loadDetailsByPayjoinId runs.
    _watchedPayjoinId = null;
    await _payjoinSubscription?.cancel();
    if (_superseded(generation)) return;
    final initial = await _getPayjoinByIdUsecase.execute(payjoinId);
    if (_superseded(generation)) return;
    final PayjoinSession initialPayjoin;
    switch (initial) {
      case Ok(:final value):
        initialPayjoin = value;
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
        return;
    }
    _payjoinSubscription = _watchPayjoinUsecase
        .execute(ids: [payjoinId], network: initialPayjoin.network)
        .listen((result) {
          if (isClosed) return;
          switch (result) {
            case Ok():
              unawaited(_loadDetailsByPayjoinId(payjoinId));
            case Err(:final failure):
              _onWatchFailure(failure, 'payjoin watch');
          }
        });

    // Read the render state after arming the watcher, as before network
    // scoping: the prefetch above selects the filter, not the state to render.
    return _loadDetailsByPayjoinId(payjoinId);
  }

  Future<void> initByPayjoinTxId(
    String txId, {
    required String walletId,
  }) async {
    _reload ??= () => initByPayjoinTxId(txId, walletId: walletId);
    final generation = ++_initGeneration;
    await _waitForPayjoinStorageUsecase.execute();
    if (_superseded(generation)) return;
    final result = await _getPayjoinByTxIdUsecase.execute(
      txId,
      walletId: walletId,
    );
    if (_superseded(generation)) return;
    switch (result) {
      case Ok(:final value):
        await initByPayjoinId(value.id);
        return;
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
    }
  }

  Future<void> _loadDetailsByPayjoinId(String payjoinId) async {
    // Not final: Dart 3.14.0 AOT crashes on a switch-assigned final captured by a closure (dart-lang/sdk#64917).
    PayjoinSession payjoin;
    switch (await _getPayjoinByIdUsecase.execute(payjoinId)) {
      case Ok(:final value):
        payjoin = value;
      case Err(:final failure):
        if (isClosed) return;
        emit(state.copyWith(failure: failure));
        return;
    }

    // Render persisted session state immediately. A direct wallet sync can
    // take tens of seconds, but an aborted/completed transition is already
    // authoritative enough to update the title, status and button now.
    if (isClosed) return;
    emit(
      state.copyWith(
        transaction:
            state.transaction?.copyWith(payjoin: payjoin) ??
            Transaction(payjoin: payjoin),
        // This is the reload the payjoin watcher drives, so it is where a
        // stale broadcast failure would otherwise sit under the button after
        // the session has already moved on.
        failure: null,
      ),
    );
    var wallet = state.wallet;
    if (wallet == null) {
      switch (await _getTransactionWalletUsecase.execute(payjoin.walletId)) {
        case Ok(:final value):
          wallet = value;
        case Err(:final failure):
          if (isClosed) return;
          emit(state.copyWith(failure: failure));
          return;
      }
    }
    if (isClosed) return;
    emit(state.copyWith(wallet: wallet));

    // Once a proposal exists, the negotiated txid is known. Query it
    // directly before the aggregate transaction loader, whose unrelated
    // exchange/swap lookups can be slow. This lets a receiver converge to
    // the sender's completed broadcast immediately.
    if (payjoin.txId != null) {
      final broadcast = await _syncBroadcastTransactionForPayjoin(payjoin);
      if (broadcast != null) {
        await _showBroadcastTransaction(payjoin, broadcast);
        return;
      }
    }

    // The broadcast transaction (the payjoin one, or the original on a
    // fallback) is usually already in the local wallet database by the
    // time this screen opens — the repository fires a targeted sync right
    // after any broadcast. Resolve it NOW instead of waiting for the next
    // organic sync to trigger the watchers below: without this the screen
    // sat on payjoin-session-only data (a stale "requested"/"proposed"
    // status and no transaction) even though the payment was already
    // on-chain (observed live on both sides of a fallback).
    var broadcastTxId = await _broadcastTxIdForPayjoin(payjoin);
    if (broadcastTxId == null && payjoin.txId == null && !payjoin.isOngoing) {
      // Resolved session whose broadcast isn't visible locally yet (the
      // user tapped "view details" within seconds of the broadcast, before
      // any sync pulled it in). Force a DIRECT sync'd lookup — the
      // repository's per-transaction sync path is not routed through the
      // sync coordinator, so it can't be throttled away — and wait for it,
      // so the user lands straight on the transaction view instead of a
      // payjoin-session placeholder that swaps out moments later
      // (observed live on the receiver side of an aborted payjoin). A
      // receiver with a published proposal also takes this path while its
      // persisted status is still in progress: it already knows the
      // negotiated txid, and the sender may have broadcast it while this
      // wallet was waiting for its background watcher.
      broadcastTxId = (await _syncBroadcastTransactionForPayjoin(payjoin))
          ?.txId;
    }
    if (broadcastTxId != null) {
      // Reset so _loadDetailsByWalletTxId re-arms its own payjoin watcher
      // after this by-payjoin-id one is cancelled. Also cancel the two
      // per-txid watchers a previous pass may have armed — otherwise they
      // keep watching the same txid as _walletTransactionSubscription and
      // double-reload once it lands.
      await _stopPayjoinTransactionWatchers();
      await initByWalletTxId(broadcastTxId, walletId: payjoin.walletId);
      return;
    }

    if (payjoin.txId != null) {
      // Listen for the payjoin transaction to be broadcasted.
      await _payjoinTxSubscription?.cancel();
      _payjoinTxSubscription = _watchWalletTransactionByTxIdUsecase
          .execute(txId: payjoin.txId!, walletId: payjoin.walletId)
          .listen((_) async {
            // An event can arrive around close() (the usecase stream and the
            //  repo's watchers outlive this cubit); never emit on a closed
            //  cubit (_loadDetailsByWalletTxId emits).
            if (isClosed) return;
            // Reset so _loadDetailsByWalletTxId re-arms its own payjoin
            // watcher after this by-payjoin-id one is cancelled.
            _watchedPayjoinId = null;
            await _payjoinSubscription?.cancel();
            await _loadDetailsByWalletTxId(
              payjoin.txId!,
              walletId: payjoin.walletId,
            );
          });
    }
    if (payjoin.originalTxId != null) {
      // Listen for the payjoin original transaction to be broadcasted.
      await _payjoinOriginalTxSubscription?.cancel();
      _payjoinOriginalTxSubscription = _watchWalletTransactionByTxIdUsecase
          .execute(txId: payjoin.originalTxId!, walletId: payjoin.walletId)
          .listen((_) async {
            // See the txId watcher above.
            if (isClosed) return;
            _watchedPayjoinId = null;
            await _payjoinSubscription?.cancel();
            await _loadDetailsByWalletTxId(
              payjoin.originalTxId!,
              walletId: payjoin.walletId,
            );
          });
    }

    // The session is resolved but its broadcast transaction isn't visible
    // in the local wallet database yet — fire a targeted sync so the
    // watchers armed above swap this screen to the real transaction
    // promptly instead of at the next scheduled sync (same gap
    // _watchPayjoinForWalletTx closes on the by-wallet-tx path).
    if (!payjoin.isOngoing) {
      unawaited(_syncWallet(payjoin.walletId));
    }
  }

  /// The txid of this payjoin session's transaction that actually reached
  /// the chain AND is already visible as a wallet transaction locally — the
  /// payjoin transaction when the negotiation completed, or the original
  /// transaction when the session fell back to a plain broadcast. Null while
  /// neither is visible yet (session still ongoing, or the wallet hasn't
  /// synced the broadcast in).
  Future<String?> _broadcastTxIdForPayjoin(PayjoinSession payjoin) async {
    for (final txId in [payjoin.txId, payjoin.originalTxId]) {
      if (txId == null) continue;
      // Nothing found for this txid is not a failure: try the next candidate.
      final transactions = switch (await _getTransactionsByTxIdUsecase.execute(
        txId,
      )) {
        Ok(:final value) => value,
        Err() => const <Transaction>[],
      };
      final isVisibleInWallet = transactions.any(
        (tx) => tx.walletId == payjoin.walletId && tx.walletTransaction != null,
      );
      if (isVisibleInWallet) return txId;
    }
    return null;
  }

  /// Same candidates as [_broadcastTxIdForPayjoin], but each lookup forces a
  /// direct electrum-backed sync first, pulling a just-broadcast transaction
  /// into the local wallet database on demand. Bounded by one sync per
  /// candidate; best-effort — a failed lookup just means the watchers armed
  /// by the caller resolve it later.
  Future<({String txId, WalletTransaction walletTransaction})?>
  _syncBroadcastTransactionForPayjoin(PayjoinSession payjoin) async {
    for (final txId in [payjoin.txId, payjoin.originalTxId]) {
      if (txId == null) continue;
      final result = await _getWalletTransactionUsecase.execute(
        txId: txId,
        walletId: payjoin.walletId,
        sync: true,
      );
      switch (result) {
        case Ok(:final value):
          if (value != null) return (txId: txId, walletTransaction: value);
        case Err(:final failure):
          log.warning(
            'Forced lookup of payjoin broadcast tx failed: ${failure.logMessage}',
          );
      }
    }
    return null;
  }

  Future<void> _showBroadcastTransaction(
    PayjoinSession payjoin,
    ({String txId, WalletTransaction walletTransaction}) broadcast,
  ) async {
    if (isClosed) return;
    await _stopPayjoinTransactionWatchers();
    if (isClosed) return;
    final latestPayjoin = switch (await _getPayjoinByIdUsecase.execute(
      payjoin.id,
    )) {
      Ok(:final value) => value,
      // The session was already rendered above; keep what we have rather
      // than failing a screen that is showing correct data.
      Err() => payjoin,
    };
    if (isClosed) return;
    // The transaction is already resolved; a failed wallet read hides the
    // wallet row rather than replacing a correct screen with an error.
    final wallet = state.wallet ?? await _walletOrNull(latestPayjoin.walletId);
    if (isClosed) return;
    emit(
      state.copyWith(
        transaction: Transaction(
          walletTransaction: broadcast.walletTransaction,
          payjoin: latestPayjoin,
        ),
        wallet: wallet,
        // Resolving to the broadcast transaction is a successful load.
        failure: null,
      ),
    );

    await _walletTransactionSubscription?.cancel();
    _walletTransactionSubscription = _watchWalletTransactionByTxIdUsecase
        .execute(txId: broadcast.txId, walletId: payjoin.walletId)
        .listen((_) {
          if (!isClosed) {
            unawaited(
              _loadDetailsByWalletTxId(
                broadcast.txId,
                walletId: payjoin.walletId,
              ),
            );
          }
        });
  }

  Future<void> _stopPayjoinTransactionWatchers() async {
    _watchedPayjoinId = null;
    await _payjoinSubscription?.cancel();
    await _payjoinTxSubscription?.cancel();
    await _payjoinOriginalTxSubscription?.cancel();
    _payjoinSubscription = null;
    _payjoinTxSubscription = null;
    _payjoinOriginalTxSubscription = null;
  }

  /// Renders a live flow update without replacing its resolved wallet
  /// transaction or changing the status of an independent details read.
  void showOrder(Order order) {
    final current = state.transaction;
    final session = _currentExchangeSession?.call();
    if (current != null &&
        (current.order?.orderId != order.orderId || _orderSession != session)) {
      return;
    }
    _orderSession = session;
    emit(
      state.copyWith(
        transaction:
            current?.copyWith(order: order) ?? Transaction(order: order),
      ),
    );
  }

  /// Asks for a new price of the expired order on screen: the order with it,
  /// or why not. Null when nothing was asked: no order, or an action running.
  Future<Result<Order, TransactionFailure>?> refreshOrderPrice() =>
      _runOrderAction(_refreshTransactionOrderUsecase.execute);

  /// Cancels the order on screen: the cancelled order, or why not. Null when
  /// nothing was asked.
  Future<Result<Order, TransactionFailure>?> cancelOrder() => _runOrderAction(
    (order) => _cancelTransactionOrderUsecase.execute(order.orderId),
  );

  /// Only an order that can no longer be refreshed stays in the state: the
  /// page explains it for as long as it shows. Any other failure is the
  /// caller's to show once.
  Future<Result<Order, TransactionFailure>?> _runOrderAction(
    Future<Result<Order, TransactionFailure>> Function(Order order) run,
  ) async {
    final order = state.transaction?.order;
    if (order == null || state.isOrderActionRunning) return null;
    emit(state.copyWith(isOrderActionRunning: true, failure: null));
    final result = await run(order);
    if (isClosed) return null;
    switch (result) {
      case Ok(:final value):
        emit(state.copyWith(isOrderActionRunning: false));
        showOrder(value);
      case Err(failure: final TransactionOrderNotRefreshableFailure failure):
        emit(state.copyWith(isOrderActionRunning: false, failure: failure));
      case Err():
        emit(state.copyWith(isOrderActionRunning: false));
    }
    return result;
  }

  /// Shows [transaction] as the caller already holds it, a history row for
  /// instance, so the details render before any load. A load replaces it with
  /// what it resolves; one that fails leaves it on screen.
  ///
  /// [walletId] names the wallet the load will resolve. It is read at once, a
  /// local read, so the wallet row and the actions that need the wallet do not
  /// wait for the slower load and shift the rows when they arrive.
  ///
  /// A recovered swap is never shown this way: what it paid out is on its
  /// counterpart leg, which only the load resolves, and until then the amount
  /// sent would headline as the amount received.
  void showTransaction(Transaction transaction, {String? walletId}) {
    if (state.transaction != null) return;
    if (transaction.swap?.recovered == true) return;
    final order = transaction.order;
    _seededOrderId = order?.orderId;
    _orderSession = order == null ? null : _currentExchangeSession?.call();
    emit(state.copyWith(transaction: transaction));
    if (order != null) {
      if (transaction == Transaction(order: order)) {
        unawaited(initByOrderId(order.orderId));
      } else {
        unawaited(_loadDetailsByOrderId(order.orderId));
      }
    }
    if (walletId != null) unawaited(_showWallet(walletId));
  }

  /// Best effort: the load resolves the wallet anyway, and wins when it got
  /// there first.
  Future<void> _showWallet(String walletId) async {
    final wallet = await _walletOrNull(walletId);
    if (isClosed || wallet == null || state.wallet != null) return;
    emit(state.copyWith(wallet: wallet));
  }

  Future<void> initByOrderId(String orderId) async {
    _reload = () => _loadDetailsByOrderId(orderId);
    await _loadDetailsByOrderId(orderId);
  }

  Future<void> retryOrderDetails() async {
    final order = state.transaction?.order;
    if (order == null ||
        state.orderDetailsStatus != OrderDetailsStatus.failedOffline) {
      return;
    }
    await _loadDetailsByOrderId(order.orderId);
  }

  Future<void> _loadDetailsByOrderId(String orderId) async {
    final generation = ++_orderLoadGeneration;
    final session = _currentExchangeSession?.call();
    final enrichSeed = _seededOrderId == orderId;
    bool stale() {
      if (isClosed || generation != _orderLoadGeneration) return true;
      final current = state.transaction;
      if (session != _currentExchangeSession?.call()) {
        if (current != null &&
            current.order?.orderId == orderId &&
            _orderSession == session) {
          _seededOrderId = null;
          _orderSession = null;
          emit(
            state.copyWith(
              transaction: current == Transaction(order: current.order)
                  ? null
                  : current.copyWith(order: null),
              orderDetailsStatus: OrderDetailsStatus.notRequested,
              failure: null,
            ),
          );
        }
        return true;
      }
      return enrichSeed && current?.order?.orderId != orderId;
    }

    if (enrichSeed &&
        state.transaction?.order?.orderId == orderId &&
        state.orderDetailsStatus != OrderDetailsStatus.complete) {
      emit(state.copyWith(orderDetailsStatus: OrderDetailsStatus.loading));
    }

    switch (await _getTransactionOrderUsecase.execute(orderId)) {
      case Ok(:final value):
        if (stale()) return;
        final current = state.transaction;
        _orderSession = session;
        emit(
          state.copyWith(
            transaction: current != null && current.order?.orderId == orderId
                ? current.copyWith(order: value)
                : Transaction(order: value),
            orderDetailsStatus: OrderDetailsStatus.complete,
            failure: null,
          ),
        );
        if (enrichSeed && current != Transaction(order: current?.order)) {
          return;
        }
        await _resolveOrderWallet(value, stale);
      case Err(:final failure):
        if (stale()) return;
        final status = state.orderDetailsStatus;
        final loadingSeed =
            status == OrderDetailsStatus.loading &&
            state.transaction?.order?.orderId == orderId;
        final offline =
            loadingSeed && failure is TransactionOrderUnavailableFailure;
        emit(
          state.copyWith(
            orderDetailsStatus: offline
                ? OrderDetailsStatus.failedOffline
                : loadingSeed
                ? OrderDetailsStatus.notRequested
                : status,
            failure: offline ? null : failure,
          ),
        );
    }
  }

  Future<void> _resolveOrderWallet(Order order, bool Function() stale) async {
    // Check if a transaction with the same transaction ID can be found
    // and initialize the transaction details with it.
    // The payjoin txid is the fallback: the exchange can know the payjoin it
    // broadcast before it reports its own payout txid, and without this the
    // screen would sit on order-only details until that txid lands.
    final txId = order.transactionId ?? order.payjoin?.txid;
    if (txId != null) {
      // A failed transaction lookup is not fatal here: fall through and show
      // the order details on their own.
      final txs = switch (await _getTransactionsByTxIdUsecase.execute(txId)) {
        Ok(:final value) => value,
        Err() => const <Transaction>[],
      };
      if (stale()) return;
      for (final transaction in txs) {
        // A matching exchange order can exist before its wallet transaction.
        // Only delegate to wallet details when a local wallet is known.
        final walletId =
            transaction.walletTransaction?.walletId ??
            transaction.swap?.walletId ??
            transaction.orderSwap?.canonicalWalletId ??
            transaction.payjoin?.walletId;
        if (walletId == null) continue;
        await initByWalletTxId(txId, walletId: walletId);
        return;
      }
    }
  }

  /// Returns the outcome so the caller can surface it, the same way
  /// [deleteTransactionNote] does. A note failure must not go into
  /// `state.failure`: nothing renders that once a transaction is on screen, so
  /// it would fail silently.
  @useResult
  Future<Result<Null, TransactionFailure>> saveTransactionLabel(
    String note,
  ) async {
    final walletTransaction = state.walletTransaction;
    if (walletTransaction == null) return const Ok(null);

    final Label storedLabel;
    switch (await _saveTransactionNoteUsecase.execute(
      transactionId: walletTransaction.txId,
      label: note,
      origin: walletTransaction.walletId,
      existingLabels: walletTransaction.labels.length,
    )) {
      case Ok(:final value):
        storedLabel = value;
      case Err(:final failure):
        // Never render an unsaved note as saved.
        return Err(failure);
    }
    if (isClosed ||
        state.walletTransaction?.txId != walletTransaction.txId ||
        state.walletTransaction?.walletId != walletTransaction.walletId) {
      return const Ok(null);
    }

    final updatedWalletransaction = state.transaction?.walletTransaction
        ?.copyWith(
          labels: [
            ...?state.transaction?.walletTransaction?.labels,
            storedLabel,
          ],
        );
    emit(
      state.copyWith(
        transaction: state.transaction?.copyWith(
          walletTransaction: updatedWalletransaction,
        ),
      ),
    );
    return const Ok(null);
  }

  /// A watch stream ended in a failure, so live updates for it have stopped;
  /// pull-to-refresh re-runs the load, which starts the watchers again.
  ///
  /// Logged either way. Stored only while nothing is on screen, where it
  /// drives the full-screen load error. Once a transaction is shown nothing
  /// renders `state.failure`, and storing it could overwrite a Payjoin broadcast
  /// failure the button is showing, so the data already shown is kept instead.
  void _onWatchFailure(TransactionFailure failure, String watcher) {
    log.warning('Transaction details $watcher stopped: ${failure.runtimeType}');
    if (state.transaction != null) return;
    emit(state.copyWith(failure: failure));
  }

  bool broadcastPayjoinOriginalTx() {
    if (state.isBroadcastingPayjoinOriginalTx) return false;
    final payjoin = state.payjoin;
    if (payjoin == null || !payjoin.canManuallyBroadcastOriginal) return false;
    emit(state.copyWith(isBroadcastingPayjoinOriginalTx: true, failure: null));
    unawaited(_broadcastPayjoinOriginalTx(payjoin));
    return true;
  }

  Future<void> _broadcastPayjoinOriginalTx(PayjoinSession payjoin) async {
    final result = await _broadcastOriginalTransactionUsecase.execute(payjoin);
    if (isClosed) return;

    switch (result) {
      case Err(failure: TransactionPayjoinFallbackUnavailableFailure()):
        // Not a failed attempt: the original is simply gone. Re-read the
        // session so the screen shows why, instead of an error.
        await _loadDetailsByPayjoinId(payjoin.id);
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
      case Ok(:final value):
        emit(
          state.copyWith(
            transaction: state.transaction?.copyWith(payjoin: value),
          ),
        );
        // Enrich asynchronously: do not keep the screen loading while
        // Electrum indexes the broadcast.
        unawaited(_resolveBroadcastTransaction(value));
    }

    // Every branch falls through to here on purpose: no branch may return
    // early, or the action keeps its progress bar spinning forever.
    if (!isClosed) {
      emit(state.copyWith(isBroadcastingPayjoinOriginalTx: false));
    }
  }

  @useResult
  Future<Result<bool, TransactionFailure>> canBroadcastPayjoinOriginalTx() {
    final payjoin = state.payjoin;
    if (payjoin == null) return Future.value(const Ok(false));
    return _broadcastOriginalTransactionUsecase.canExecute(payjoin);
  }

  /// Retries the retained proposal of a paused Payjoin send. The Send page
  /// owns this action only while it is on screen; after the handoff the
  /// details are the only screen left, and without this a paused proposal
  /// could never be retried again.
  bool retryPayjoinProposal() {
    if (state.isRetryingPayjoinProposal) return false;
    final payjoin = state.payjoin;
    if (payjoin is! PayjoinSenderSession || !payjoin.canRetryProposal) {
      return false;
    }
    emit(state.copyWith(isRetryingPayjoinProposal: true, failure: null));
    unawaited(_retryPayjoinProposal(payjoin));
    return true;
  }

  Future<void> _retryPayjoinProposal(PayjoinSenderSession payjoin) async {
    final result = await _retryPayjoinProposalUsecase.execute(payjoin);
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        // The watcher also observes the session; adopt the retried one so the
        // paused reason and the retry action go away at once. Only for the
        // same session: a newer one observed meanwhile must win.
        final current = state.transaction;
        emit(
          state.copyWith(
            transaction: current != null && current.payjoin?.id == value.id
                ? current.copyWith(payjoin: value)
                : current,
            isRetryingPayjoinProposal: false,
          ),
        );
      case Err(:final failure):
        // The failure is rendered beside the retry, and the action is re-armed
        // in the same emit: no branch may leave its button disabled forever.
        emit(
          state.copyWith(failure: failure, isRetryingPayjoinProposal: false),
        );
    }
  }

  Future<void> _resolveBroadcastTransaction(PayjoinSession payjoin) async {
    final broadcast = await _syncBroadcastTransactionForPayjoin(payjoin);
    if (broadcast != null && !isClosed) {
      await _showBroadcastTransaction(payjoin, broadcast);
    }
  }

  /// Deletes a transaction note. Returns the [Result] so the caller can give
  /// the user feedback on failure; on success the note is dropped from state.
  @useResult
  Future<Result<void, TransactionFailure>> deleteTransactionNote(
    Label note,
  ) async {
    final walletTransaction = state.walletTransaction;
    final stored = walletTransaction?.labels
        .where((label) => label.id == note.id)
        .firstOrNull;
    if (walletTransaction == null ||
        stored == null ||
        LabelSystem.isSystemLabel(stored.label)) {
      return const Ok(null);
    }

    final result = await _deleteTransactionNoteUsecase.execute(note.id);
    if (result case Ok()
        when !isClosed &&
            state.walletTransaction?.txId == walletTransaction.txId &&
            state.walletTransaction?.walletId == walletTransaction.walletId) {
      final updatedLabels = [...?state.transaction?.walletTransaction?.labels];
      updatedLabels.removeWhere((label) => label.id == note.id);

      final updatedWalletTransaction = state.transaction?.walletTransaction
          ?.copyWith(labels: updatedLabels);
      emit(
        state.copyWith(
          transaction: state.transaction?.copyWith(
            walletTransaction: updatedWalletTransaction,
          ),
        ),
      );
    }
    // On Err the note is kept in state; the caller surfaces the failure.
    return result;
  }

  Future<Set<String>> fetchDistinctLabels() =>
      _getTransactionNoteSuggestionsUsecase.execute();

  /// Drives a stranded swap's claim/refund directly on the script path, without
  /// the watcher or any Boltz API call. Returns whether an attempt started;
  /// progress is reflected by [TransactionDetailsState.retryingSwap] and a
  /// failure by [TransactionDetailsState.swapRetryFailure].
  bool retrySwap() {
    if (state.retryingSwap) return false;
    final swap = state.swap;
    if (swap == null || !swap.requiresAction) return false;
    emit(state.copyWith(retryingSwap: true, failure: null));
    unawaited(_retrySwap(swap));
    return true;
  }

  Future<void> _retrySwap(Swap swap) async {
    final result = await _retrySwapUsecase.execute(swap: swap);
    switch (result) {
      case Ok(:final value):
        if (!isClosed) {
          emit(
            state.copyWith(
              transaction: state.transaction?.copyWith(swap: value),
            ),
          );
        }
      case Err(:final failure):
        log.warning(
          'Transaction details swap retry failed: ${failure.runtimeType}',
        );
        if (!isClosed) {
          emit(
            state.copyWith(
              failure: TransactionSwapRetryFailure(failure.logMessage),
            ),
          );
        }
    }
    // Always clear the flag, whichever branch ran, or the bar spins forever.
    if (!isClosed) {
      emit(state.copyWith(retryingSwap: false));
    }
  }
}
