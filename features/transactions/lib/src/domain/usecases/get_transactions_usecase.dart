import 'package:exchange/exchange.dart';
import 'package:preferences/preferences.dart';
import 'package:swaps/swaps.dart';
import 'package:transactions/src/domain/entities/wallet_transaction.dart';
import 'package:transactions/src/domain/repositories/wallet_transaction_repository.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:meta/meta.dart';
import 'package:transactions/src/domain/usecases/label_exchange_orders_usecase.dart';
import 'package:swaps/order_swaps.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/entities/transaction_history.dart';
import 'package:transactions/src/domain/usecases/get_transaction_order_swaps_usecase.dart';
import 'package:transactions/src/domain/usecases/order_swap_transaction_match.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart';

/// How [GetTransactionsUsecase] obtains exchange orders for the history list.
enum ExchangeOrdersMode {
  /// Skip reading exchange orders (local wallet activity only).
  skip,

  /// Read cached exchange orders only (zero network I/O).
  cachedOnly,

  /// Synchronize exchange orders incrementally and fall back to warm cache on
  /// transient network/load failures for a verified active session.
  sync,

  /// Direct full network scan with zero cache read or stale fallback (used by
  /// CSV export).
  authoritativeNetwork,
}

class GetTransactionsUsecase {
  final Preferences _settingsRepository;
  final WalletTransactionRepository _walletTransactionRepository;
  final SwapStore _swapStore;
  final PayjoinSessions _payjoinSessions;
  final Exchange _exchange;
  final LabelExchangeOrdersUsecase _labelExchangeOrdersUsecase;
  final GetTransactionOrderSwapsUsecase _getTransactionOrderSwapsUsecase;

  GetTransactionsUsecase({
    required this._settingsRepository,
    required this._walletTransactionRepository,
    required this._swapStore,
    required this._payjoinSessions,
    required this._exchange,
    required this._labelExchangeOrdersUsecase,
    required this._getTransactionOrderSwapsUsecase,
  });

  @useResult
  Future<Result<TransactionHistory, TransactionFailure>> execute({
    String? walletId,
    bool sync = false,
    ExchangeOrdersMode exchangeOrdersMode = ExchangeOrdersMode.sync,
  }) async {
    try {
      final SettingsEntity settings;
      switch (await _settingsRepository.fetch()) {
        case Ok(:final value):
          settings = value;
        case Err():
          return const Err(
            TransactionUnexpectedFailure('Preferences read failed'),
          );
      }
      final environment = settings.environment;
      final supportsExchange = NetworkCapabilities.supports(
        environment.bitcoinNetwork,
        NetworkCapability.exchange,
      );
      final capturedSession = supportsExchange
          ? _exchange.currentSession
          : null;
      List<Order> orders;
      ExchangeOrdersInHistory exchangeOrdersRead;
      if (!supportsExchange) {
        orders = const <Order>[];
        exchangeOrdersRead = const ExchangeOrdersNotOffered();
      } else if (exchangeOrdersMode == ExchangeOrdersMode.skip) {
        orders = const <Order>[];
        exchangeOrdersRead = const ExchangeOrdersPending();
      } else {
        final exchangeOrders = _exchange.orders(
          environment.requireHistoricalTestnet()
              ? ExchangeEnvironment.testnet
              : ExchangeEnvironment.mainnet,
        );
        switch (exchangeOrdersMode) {
          case ExchangeOrdersMode.skip:
            throw StateError('unreachable');
          case ExchangeOrdersMode.cachedOnly:
            switch (await exchangeOrders.getCachedOrders()) {
              case Ok(:final value) when value.isWarm:
                orders = value.orders;
                exchangeOrdersRead = const ExchangeOrdersCached();
              case Ok():
                orders = const <Order>[];
                exchangeOrdersRead = const ExchangeOrdersPending();
              case Err():
                orders = const <Order>[];
                exchangeOrdersRead = const ExchangeOrdersPending();
            }
          case ExchangeOrdersMode.authoritativeNetwork:
            switch (await exchangeOrders.getOrdersUncached()) {
              case Ok(:final value):
                orders = value;
                exchangeOrdersRead = const ExchangeOrdersMerged();
                if (_exchange.currentSession == capturedSession) {
                  await _labelExchangeOrdersUsecase.execute(orders: orders);
                }
              case Err(:final failure):
                log.warning(
                  'Exchange orders unavailable: ${failure.runtimeType}',
                );
                orders = const <Order>[];
                exchangeOrdersRead = ExchangeOrdersInHistory.ofFailure(failure);
            }
          case ExchangeOrdersMode.sync:
            switch (await exchangeOrders.getOrders()) {
              case Ok(:final value):
                orders = value;
                exchangeOrdersRead = const ExchangeOrdersMerged();
                if (_exchange.currentSession == capturedSession) {
                  await _labelExchangeOrdersUsecase.execute(orders: orders);
                }
              case Err(:final failure):
                log.warning(
                  'Exchange orders unavailable: ${failure.runtimeType}',
                );
                final canUseStaleCache =
                    (failure is ExchangeNetworkFailure ||
                        failure is ExchangeOrderLoadFailure) &&
                    capturedSession != null &&
                    _exchange.currentSession == capturedSession;
                if (canUseStaleCache) {
                  switch (await exchangeOrders.getCachedOrders()) {
                    case Ok(:final value) when value.isWarm:
                      orders = value.orders;
                      exchangeOrdersRead = ExchangeOrdersStale(failure);
                    case _:
                      orders = const <Order>[];
                      exchangeOrdersRead = ExchangeOrdersInHistory.ofFailure(
                        failure,
                      );
                  }
                } else {
                  orders = const <Order>[];
                  exchangeOrdersRead = ExchangeOrdersInHistory.ofFailure(
                    failure,
                  );
                }
            }
        }
      }

      final (
        walletResult,
        payjoinResult,
        swapResult,
        loadedOrderSwaps,
      ) = await (
        _walletTransactionRepository.getWalletTransactions(
          walletId: walletId,
          sync: sync,
          environment: environment,
        ),
        _payjoinSessions.list(
          PayjoinSessionFilter(
            walletId: walletId,
            network: environment.bitcoinNetwork,
          ),
        ),
        _swapStore.all(walletId: walletId),
        // The order-swap store is not scoped to the active network.
        supportsExchange
            ? _getTransactionOrderSwapsUsecase.execute(walletId: walletId)
            : Future.value(
                const Ok<List<OrderSwapRecord>, TransactionFailure>([]),
              ),
      ).wait;
      // Re-verify the Exchange session after async wallet/swap/payjoin reads so
      // an account switch or sign-out mid-aggregation never emits old orders.
      if (supportsExchange &&
          orders.isNotEmpty &&
          _exchange.currentSession != capturedSession) {
        orders = const <Order>[];
        exchangeOrdersRead = _exchange.currentSession == null
            ? const ExchangeOrdersNoAccount()
            : const ExchangeOrdersPending();
      }
      if (walletResult case Err(:final failure)) return Err(failure);
      final walletTransactions =
          (walletResult as Ok<List<WalletTransaction>, TransactionFailure>)
              .value;
      final payjoins = switch (payjoinResult) {
        Ok(:final value) => value,
        Err() => <PayjoinSession>[],
      };
      final swaps = switch (swapResult) {
        Ok(:final value) => value,
        Err(:final failure) => () {
          log.warning(
            'Swaps unavailable; listing without them: '
            '${failure.runtimeType}',
          );
          return <Swap>[];
        }(),
      };
      // A failed swap load degrades the list rather than failing it: wallet
      // transactions are still worth showing. Logged, so a broken swap store
      // stays diagnosable.
      if (loadedOrderSwaps case Err(:final failure)) {
        log.warning(
          'Order swaps unavailable; listing without them: '
          '${failure.runtimeType}',
        );
      }
      final resolvedOrderSwaps = switch (loadedOrderSwaps) {
        Ok(:final value) => value,
        Err() => const <OrderSwapRecord>[],
      };
      final orderSwaps = [...resolvedOrderSwaps];
      final canonicalOrderSwaps = <OrderSwapWalletLeg, OrderSwapRecord>{};
      final secondaryOrderSwapLegs = <OrderSwapWalletLeg>{};
      for (final orderSwap in resolvedOrderSwaps) {
        final canonical = canonicalOrderSwapWalletLeg(orderSwap);
        if (canonical != null) canonicalOrderSwaps[canonical] = orderSwap;
        secondaryOrderSwapLegs.addAll(secondaryOrderSwapWalletLegs(orderSwap));
      }

      final swapBuckets = <String, List<int>>{};
      for (var index = 0; index < swaps.length; index++) {
        final swap = swaps[index];
        for (final txId in {swap.sendTxId, swap.receiveTxId, swap.refundTxId}) {
          if (txId != null) swapBuckets.putIfAbsent(txId, () => []).add(index);
        }
      }
      final payjoinBuckets = <String, List<int>>{};
      for (var index = 0; index < payjoins.length; index++) {
        final payjoin = payjoins[index];
        for (final txId in {payjoin.txId, payjoin.originalTxId}) {
          if (txId != null) {
            payjoinBuckets.putIfAbsent(txId, () => []).add(index);
          }
        }
      }
      final orderBuckets = <String, List<int>>{};
      for (var index = 0; index < orders.length; index++) {
        final order = orders[index];
        // The payjoin is broadcast before the payout txid is reported.
        for (final txId in {order.transactionId, order.payjoin?.txid}) {
          if (txId != null) orderBuckets.putIfAbsent(txId, () => []).add(index);
        }
      }
      final consumedPayjoinIndices = <int>{};
      final consumedOrderIndices = <int>{};
      final consumedOrderSwapIndices = <int>{};
      final orderSwapIndexQueues = <OrderSwapRecord, List<int>>{};
      final nextOrderSwapQueueIndices = <OrderSwapRecord, int>{};
      for (var index = 0; index < orderSwaps.length; index++) {
        orderSwapIndexQueues
            .putIfAbsent(orderSwaps[index], () => [])
            .add(index);
      }

      // Add related payjoins, swaps and orders to the broadcasted wallet transactions
      //  as they should be linked and form a single Transaction entity.
      // In the future if swaps or orders can also be payjoins, we should do the same
      //  as with wallet transactions with the remaining payjoins and swaps
      //  that are not broadcasted yet. Currently this is not the case yet and so
      //  the only combination we need to handle is that a wallet transaction can
      //  have a payjoin, swap or order associated with it. A combination of a
      //  swap or order and payjoin is not possible currently.
      final broadcastedTransactions = walletTransactions
          .map((wt) {
            Swap? swap;
            for (final index in swapBuckets[wt.txId] ?? const <int>[]) {
              final s = swaps[index];
              final claimedLeg =
                  (wt.isOutgoing && s.sendTxId == wt.txId) ||
                  (wt.isIncoming &&
                      (s.receiveTxId == wt.txId || s.refundTxId == wt.txId));
              final legInItsWallet = switch (s) {
                ChainSwap(:final receiveWalletId)
                    when wt.isIncoming && s.receiveTxId == wt.txId =>
                  receiveWalletId == wt.walletId,
                _ => s.walletId == wt.walletId,
              };
              final lockedSat = switch (s) {
                LnSendSwap(:final paymentAmount) => paymentAmount,
                _ => s.amountSat,
              };
              if (claimedLeg &&
                  legInItsWallet &&
                  (lockedSat == 0 || wt.amountSat <= lockedSat) &&
                  _transactionPaysSwapAddress(wt, s)) {
                swap = s;
                break;
              }
            }
            final orderSwap =
                canonicalOrderSwaps[(txId: wt.txId, walletId: wt.walletId)];
            if (orderSwap != null) {
              final queue = orderSwapIndexQueues[orderSwap];
              final queueIndex = nextOrderSwapQueueIndices[orderSwap] ?? 0;
              if (queue != null && queueIndex < queue.length) {
                consumedOrderSwapIndices.add(queue[queueIndex]);
                nextOrderSwapQueueIndices[orderSwap] = queueIndex + 1;
              }
            }
            PayjoinSession? payjoin;
            for (final index in payjoinBuckets[wt.txId] ?? const <int>[]) {
              if (consumedPayjoinIndices.contains(index)) continue;
              final candidate = payjoins[index];
              if ((candidate.txId == wt.txId ||
                      candidate.originalTxId == wt.txId) &&
                  // Make sure to match the direction of the payjoin, since
                  //  both a sender and receiver payjoin can exist for the
                  //  same transaction if it was done between two wallets in
                  //  the app.
                  wt.isOutgoing == candidate is PayjoinSenderSession) {
                payjoin = candidate;
                consumedPayjoinIndices.add(index);
                break;
              }
            }

            Order? order;
            for (final index in orderBuckets[wt.txId] ?? const <int>[]) {
              if (consumedOrderIndices.contains(index)) continue;
              final o = orders[index];
              if (o.toAddress != null && o.toAddress != wt.toAddress) {
                continue;
              }
              final expectedDirection = o is BuyOrder
                  ? wt.isIncoming
                  : o is SellOrder
                  ? wt.isOutgoing
                  : true;
              if (expectedDirection && _transactionCoversOrderAmount(wt, o)) {
                order = o;
                consumedOrderIndices.add(index);
                break;
              }
            }

            return Transaction(
              walletTransaction: wt,
              swap: swap,
              orderSwap: orderSwap,
              payjoin: payjoin,
              order: order,
            );
          })
          .where((transaction) {
            if (transaction.orderSwap != null) return true;
            final walletTransaction = transaction.walletTransaction;
            if (walletTransaction == null) return true;
            return !secondaryOrderSwapLegs.contains((
              txId: walletTransaction.txId,
              walletId: walletTransaction.walletId,
            ));
          })
          .toList();

      // A single swap can surface multiple on-chain legs in the user's own
      // wallets — most importantly a refunded chain swap, whose lockup output
      // and refund-back land on the SAME wallet. Represent each swap with a
      // single row: its canonical leg (swap.txId — the lockup for send/chain,
      // the claim for receive). Drop the secondary leg (e.g. the refund-back
      // tx) so a refunded swap shows as one transaction, not two.
      final swapLegToKeep = <String, String>{};
      for (final tx in broadcastedTransactions) {
        final s = tx.swap;
        final wtTxId = tx.walletTransaction?.txId;
        if (s == null || wtTxId == null) continue;
        if (s.txId == wtTxId) {
          swapLegToKeep[s.id] = wtTxId; // canonical leg wins
        } else {
          swapLegToKeep.putIfAbsent(s.id, () => wtTxId);
        }
      }
      final dedupedBroadcastedTransactions = broadcastedTransactions.where((
        tx,
      ) {
        final s = tx.swap;
        if (s == null) return true;
        return tx.walletTransaction?.txId == swapLegToKeep[s.id];
      }).toList();

      // Filter out any swaps that are already included in the broadcasted transactions
      // We didn't do it in the previous step like with payjoins because one swap can
      // be associated with multiple transactions (e.g., a chain swap that has both
      // incoming and outgoing transactions). We want to make sure the swap is
      // associated with both the incoming as outgoing transaction, so we do it
      // after the broadcasted transactions are created with any associated swaps.
      final consumedSwapIndices = <int>{};
      final swapIndexQueues = <Swap, List<int>>{};
      final nextSwapQueueIndices = <Swap, int>{};
      for (var index = 0; index < swaps.length; index++) {
        swapIndexQueues.putIfAbsent(swaps[index], () => []).add(index);
      }
      for (final tx in dedupedBroadcastedTransactions) {
        if (tx.isSwap) {
          final swap = tx.swap;
          if (swap == null) continue;
          final queue = swapIndexQueues[swap];
          if (queue == null) continue;
          final queueIndex = nextSwapQueueIndices[swap] ?? 0;
          if (queueIndex < queue.length) {
            consumedSwapIndices.add(queue[queueIndex]);
            nextSwapQueueIndices[swap] = queueIndex + 1;
          }
        }
      }

      // Combine results of broadcasted transactions, remaining swaps which are
      //  ongoing and remaining payjoins that are unbroadcasted as well
      //  into a single list of Transaction entities.
      return Ok(
        TransactionHistory(
          exchangeOrders: exchangeOrdersRead,
          transactions: [
            ...dedupedBroadcastedTransactions,
            // A resolved recovered swap with no wallet tx here was only associated
            // via a default/counterpart wallet id; don't show it on that chain.
            ...swaps
                .asMap()
                .entries
                .where(
                  (entry) =>
                      !consumedSwapIndices.contains(entry.key) &&
                      !(entry.value.recovered && entry.value.status.isTerminal),
                )
                .map((entry) => entry.value)
                .map((s) => Transaction(swap: s)),
            // An aborted Payjoin means its original transaction was successfully
            // broadcast or observed. If that wallet transaction is not visible in
            // this fetch yet, do not render the terminal session as a second
            // standalone `0 sats / pending` row; the real transaction will be
            // joined through originalTxId once wallet sync catches up.
            ...payjoins
                .asMap()
                .entries
                .where(
                  (entry) =>
                      !consumedPayjoinIndices.contains(entry.key) &&
                      !entry.value.isAborted,
                )
                .map((entry) => entry.value)
                .map((p) => Transaction(payjoin: p)),
            ...orderSwaps
                .asMap()
                .entries
                .where((entry) => !consumedOrderSwapIndices.contains(entry.key))
                .map((entry) => Transaction(orderSwap: entry.value)),
            // If walletId is not null, the orders should be linked to a wallet transaction.
            // TODO: We could still check on the address of the order to see if it
            // is related to the wallet id, even without a wallet transaction yet.
            //  Another option is to persist order data and include the wallet id
            //  there already so it can be linked easily. The latter might be the
            //  most efficient and robust way for the future. But for now we assume that
            //  orders without a wallet transaction are not relevant for a specific wallet yet.
            ...(walletId == null
                ? orders
                      .asMap()
                      .entries
                      .where(
                        (entry) => !consumedOrderIndices.contains(entry.key),
                      )
                      .map((entry) => Transaction(order: entry.value))
                : <Transaction>[]),
          ],
        ),
      );
    } catch (e, stackTrace) {
      log.severe(
        message: 'Failed to fetch transactions',
        error: e,
        trace: stackTrace,
      );
      // Returned, never thrown: both callers switch on the result and have no
      // try/catch, so a throw here would strand the list on "syncing" and the
      // export screen on "loading". The log above keeps the type only: the
      // on-device log is shareable, and these errors can quote txids.
      return Err(
        TransactionAggregationFailure('aggregation failed: ${e.runtimeType}'),
      );
    }
  }

  /// The exchange tells us which address a completed order paid. Before the
  /// order is attached to one of the user's transactions, that transaction
  /// must actually have moved at least what the order claims — otherwise a
  /// wrong or hostile server figure gets attributed to unrelated funds.
  ///
  /// `>=` rather than `==` on purpose: payouts are batched, so one transaction
  /// can legitimately carry several orders and more sats than a single one.
  bool _transactionCoversOrderAmount(WalletTransaction wt, Order order) {
    final double declared;
    switch (order) {
      case BuyOrder(:final payoutAmount, :final payoutCurrency):
        if (payoutCurrency != 'BTC') return true;
        declared = payoutAmount;
      case SellOrder(:final payinAmount, :final payinCurrency):
        if (payinCurrency != 'BTC') return true;
        declared = payinAmount;
      default:
        return true;
    }
    if (!declared.isFinite) return false;
    final declaredSat = ConvertAmount.btcToSats(declared);
    if (declaredSat <= 0) return true;
    return wt.amountSat >= declaredSat;
  }

  /// A swap leg is only this transaction's if the transaction actually pays
  /// the address the swap is built around. Matching on the server-reported
  /// txid alone lets a wrong id graft a swap onto an unrelated payment.
  bool _transactionPaysSwapAddress(WalletTransaction wt, Swap swap) {
    // Liquid outputs expose the unconfidential address while a swap address is
    // confidential, so the two are not comparable here; the txid + wallet +
    // amount checks remain. TODO(swaps): unblind before comparing.
    if (!wt.isBitcoin) return true;

    final expected = <String>{
      if (wt.isOutgoing)
        ...switch (swap) {
          LnSendSwap(:final paymentAddress) => [paymentAddress],
          ChainSwap(:final paymentAddress) => [paymentAddress],
          _ => <String>[],
        },
      if (wt.isIncoming)
        ...switch (swap) {
          LnReceiveSwap(:final receiveAddress) => [?receiveAddress],
          ChainSwap(:final receiveAddress, :final refundAddress) => [
            ?receiveAddress,
            ?refundAddress,
          ],
          LnSendSwap(:final refundAddress) => [?refundAddress],
        },
    };
    // Nothing to compare against (a recovered swap carries no address): fall
    // back to the other checks rather than dropping a legitimate leg.
    if (expected.isEmpty) return true;

    return wt.outputs.any(
      (output) => output.address != null && expected.contains(output.address),
    );
  }
}
