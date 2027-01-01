part of 'transactions_cubit.dart';

enum TransactionsFilter {
  all,
  send,
  receive,
  swap,
  payjoin,
  sell,
  buy,
  withdraw,
  pay,
  funding,
  reward,
  refund;

  static const walletTypes = [all, send, receive, swap, payjoin];
  static const orderTypes = [sell, buy, withdraw, pay, funding, reward, refund];
}

@freezed
abstract class TransactionsState with _$TransactionsState {
  const factory TransactionsState({
    String? walletId,
    List<Transaction>? transactions,
    @Default(false) bool isSyncing,
    @Default({}) Set<TransactionsFilter> filters,
    @Default(false) bool exchangeOnly,
    TransactionFailure? failure,

    /// Null until the first read lands.
    ExchangeOrdersInHistory? exchangeOrders,
  }) = _TransactionsState;
  const TransactionsState._();

  List<TransactionsFilter> get availableFilters => exchangeOnly
      ? [TransactionsFilter.all, ...TransactionsFilter.orderTypes]
      : TransactionsFilter.values;

  bool get isAll => filters.isEmpty || filters.contains(TransactionsFilter.all);

  bool get isFilterActive => !isAll;

  /// Extracts ongoing swaps from transactions
  List<Transaction>? get ongoingSwaps {
    if (exchangeOnly) return const [];
    final txList = transactions;
    if (txList == null) return null;

    final ongoingList = <Transaction>[];
    for (final tx in txList) {
      if (tx.isOngoingSwap && !tx.isUnfundedSwap) {
        ongoingList.add(tx);
      }
    }

    // Sort by timestamp, newest first
    ongoingList.sort((a, b) {
      final aTime = a.timestamp ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = b.timestamp ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });

    return ongoingList;
  }

  /// The day bucket of [timestamp]. Pending transactions can't be assigned to
  /// a specific day yet, since they are in the future we assign them to a day
  /// that is always greater than any other day. This way they will always be
  /// at the top of the list when sorted by date.
  static int dayOf(DateTime? timestamp) {
    final local = timestamp?.toLocal();
    return local == null
        ? 8640000000000000 // Max milliseconds value for DateTime
        : DateTime(local.year, local.month, local.day).millisecondsSinceEpoch;
  }

  Map<int, List<Transaction>>? get transactionsByDay => _transactionsByDay();

  Map<int, List<Transaction>>? _transactionsByDay({
    bool ongoingSwapsPending = false,
  }) {
    final txList = transactions;
    if (txList == null) return null;

    final Map<int, List<Transaction>> grouped = {};

    for (final tx in txList) {
      final timestamp = ongoingSwapsPending && tx.isOngoingSwap
          ? null
          : tx.timestamp;
      final day = dayOf(timestamp);
      grouped.putIfAbsent(day, () => []).add(tx);
    }

    // Sort transactions inside each day (newest first)
    for (final txs in grouped.values) {
      txs.sort((a, b) {
        final aTime = a.timestamp ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bTime = b.timestamp ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bTime.compareTo(aTime); // descending
      });
    }

    // Sort days in descending order and preserve order with LinkedHashMap
    final sorted = SplayTreeMap<int, List<Transaction>>.from(
      grouped,
      (a, b) => b.compareTo(a), // descending key sort
    );

    return LinkedHashMap<int, List<Transaction>>.from(sorted);
  }

  Map<int, List<Transaction>>? get filteredTransactionsByDay =>
      _transactionsByFilters(filters);

  /// Funded ongoing swaps stay in the list, grouped as pending.
  Map<int, List<Transaction>>? get walletHistoryByDay =>
      _transactionsByFilters(filters, includeOngoingSwaps: true);

  bool get hasActivity =>
      (_transactionsByFilters(const {})?.isNotEmpty ?? false) ||
      (ongoingSwaps?.isNotEmpty ?? false);

  Map<int, List<Transaction>>? _transactionsByFilters(
    Set<TransactionsFilter> activeFilters, {
    bool includeOngoingSwaps = false,
  }) {
    final txByDay = _transactionsByDay(
      ongoingSwapsPending: includeOngoingSwaps,
    );
    if (txByDay == null) return null;

    final showAll =
        activeFilters.isEmpty || activeFilters.contains(TransactionsFilter.all);
    final filtered = <int, List<Transaction>>{};

    for (final entry in txByDay.entries) {
      final filteredTxs = entry.value.where((tx) {
        if (tx.isOngoingSwap && (!includeOngoingSwaps || tx.isUnfundedSwap)) {
          return false;
        }

        // We don't want to show:
        // - receive payjoin transactions that didn't get a request from the sender yet.
        // - expired or failed swaps.
        final isReceivePayjoinWithoutRequest =
            tx.isOngoingPayjoinReceiver &&
            tx.payjoin?.status == PayjoinStatus.started;

        final isExpiredOrFailedSwap =
            tx.isSwap &&
            ([
                      SwapStatus.expired,
                      SwapStatus.failed,
                    ].contains(tx.swap?.status) &&
                    tx.swap?.sendTxId == null &&
                    tx.swap?.receiveTxId == null &&
                    tx.swap?.refundTxId == null ||
                (tx.orderSwap?.localStatus == OrderSwapLocalStatus.expired &&
                    tx.orderSwap?.hasFundsMoved != true) ||
                (tx.orderSwap?.localStatus == OrderSwapLocalStatus.failed &&
                    tx.orderSwap?.hasFundsMoved != true));

        // isExpired() covers both expiry statuses the server sends, so an
        // 'Expired' order isn't shown while its 'Payment deadline expired' twin
        // is hidden.
        final isExpiredAndNotStartedOrder =
            tx.isOrder &&
            (tx.order?.isExpired() == true &&
                tx.order?.payinStatus == OrderPayinStatus.notStarted);

        if (isReceivePayjoinWithoutRequest ||
            isExpiredOrFailedSwap ||
            isExpiredAndNotStartedOrder) {
          return false;
        }

        if (exchangeOnly && !tx.isOrder) {
          return false;
        }

        if (showAll) {
          return exchangeOnly ? tx.isOrder : true;
        }

        // Swap includes both chain and Lightning swaps. Internal chain swaps
        // are deduped upstream and move funds between the user's own wallets,
        // so only they are excluded from Send and Receive among swaps.
        final isInternalChainSwap =
            tx.isChainSwap &&
            (tx.swap?.isChainSwapInternal == true ||
                tx.orderSwap?.destinationWalletId != null);

        return activeFilters.any(
          (filter) => _matchesFilter(
            tx,
            filter,
            isInternalChainSwap: isInternalChainSwap,
          ),
        );
      }).toList();

      if (filteredTxs.isNotEmpty) {
        filtered[entry.key] = filteredTxs;
      }
    }

    return filtered;
  }

  bool _matchesFilter(
    Transaction tx,
    TransactionsFilter filter, {
    required bool isInternalChainSwap,
  }) => switch (filter) {
    TransactionsFilter.all => exchangeOnly ? tx.isOrder : true,
    TransactionsFilter.send =>
      !tx.isOrder && tx.isOutgoing && !isInternalChainSwap,
    TransactionsFilter.receive =>
      !tx.isOrder && tx.isIncoming && !isInternalChainSwap,
    TransactionsFilter.swap => tx.isSwap && !tx.isPayjoin,
    TransactionsFilter.payjoin => tx.isPayjoin && !tx.isSwap,
    TransactionsFilter.sell => tx.isSellOrder,
    TransactionsFilter.buy => tx.isBuyOrder,
    TransactionsFilter.withdraw => tx.isWithdrawOrder,
    TransactionsFilter.pay => tx.isPayOrder,
    TransactionsFilter.funding => tx.isFundingOrder,
    TransactionsFilter.reward => tx.isRewardOrder,
    TransactionsFilter.refund => tx.isRefundOrder,
  };
}

/*
  Payjoin? payjoin;
            try {
              final payjoinModel = payjoins.firstWhere(
                (payjoin) => payjoin.txId == walletTransactionModel.txId,
              );
              payjoin = payjoinModel.toEntity();
            } catch (_) {
              // Transaction is not a payjoin
              payjoin = null;
            }

            Swap? swap;
            try {
              final swapModel = swaps.firstWhere((swap) {
                switch (swap) {
                  case LnReceiveSwapModel _:
                    return swap.receiveTxid == walletTransactionModel.txId;
                  case LnSendSwapModel _:
                    return swap.sendTxid == walletTransactionModel.txId;
                  case ChainSwapModel _:
                    if (walletTransactionModel.isIncoming) {
                      return swap.receiveTxid == walletTransactionModel.txId;
                    } else {
                      return swap.sendTxid == walletTransactionModel.txId;
                    }
                }
              });
              swap = swapModel.toEntity();
            } catch (_) {
              // Transaction is not a swap
              swap = null;
            }
*/

/*
final broadcastedBitcoinTxIds = broadcastedTransactions
          .whereType<BitcoinWalletTransaction>()
          .map((tx) => tx.txId);

      final walletTransactions = [
        ...broadcastedTransactions,
        ...ongoingPayjoinTransactions.where(
          (tx) =>
              !broadcastedBitcoinTxIds.contains(tx.payjoin!.txId) &&
              !broadcastedBitcoinTxIds.contains(tx.payjoin!.originalTxId),
        ),
      ];*/
