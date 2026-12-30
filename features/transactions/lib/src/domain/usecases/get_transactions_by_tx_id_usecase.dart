import '../entities/wallet_transaction.dart';

import 'package:exchange/exchange.dart';
import 'package:preferences/preferences.dart';
import 'package:swaps/swaps.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:meta/meta.dart';
import 'package:transactions/src/domain/repositories/wallet_transaction_repository.dart';
import 'package:swaps/order_swaps.dart';
import 'package:transactions/src/domain/entities/transaction.dart';
import 'package:transactions/src/domain/transaction_failure.dart';
import 'package:transactions/src/domain/usecases/get_transaction_order_swaps_usecase.dart';
import 'package:transactions/src/domain/usecases/order_swap_transaction_match.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart';

// This use case retrieves transactions by their transaction ID (txId).
// Two wallet transactions can exist for the same txId if the transaction was
// done between wallets in the app. One would be an incoming transaction and
// the other an outgoing transaction.
// Only one swap can exist for the same txId, since swaps are done between different networks
// and so they don't have the same txId for incoming and outgoing transactions.
// For payjoins, two transactions can exist for the same txId, just as with wallet transactions,
// there can be an incoming and an outgoing transaction for the same payjoin and so the same txId.
class GetTransactionsByTxIdUsecase {
  final Preferences _settingsRepository;
  final WalletTransactionRepository _walletTransactionRepository;
  final SwapStore _swapStore;
  final PayjoinSessions _payjoinSessions;
  final Exchange _exchange;
  final GetTransactionOrderSwapsUsecase _getTransactionOrderSwapsUsecase;

  GetTransactionsByTxIdUsecase({
    required this._settingsRepository,
    required this._walletTransactionRepository,
    required this._swapStore,
    required this._payjoinSessions,
    required this._exchange,
    required this._getTransactionOrderSwapsUsecase,
  });

  @useResult
  Future<Result<List<Transaction>, TransactionFailure>> execute(
    String txId,
  ) async {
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
      final exchangeOrders =
          NetworkCapabilities.supports(
            environment.bitcoinNetwork,
            NetworkCapability.exchange,
          )
          ? _exchange.orders(
              environment.requireHistoricalTestnet()
                  ? ExchangeEnvironment.testnet
                  : ExchangeEnvironment.mainnet,
            )
          : null;
      final capturedSession = exchangeOrders != null
          ? _exchange.currentSession
          : null;

      // Fetch wallet transactions, swap and payjoins by txId
      final (
        walletResult,
        swapResult,
        payjoinResult,
        orderResult,
        orderSwaps,
      ) = await (
        _walletTransactionRepository.getWalletTransactions(
          txId: txId,
          environment: environment,
        ),
        _swapStore.byTxId(txId),
        _payjoinSessions.byTransactionId(txId),
        exchangeOrders?.getOrderByTxId(txId) ??
            Future<Result<Order?, ExchangeFailure>?>.value(null),
        exchangeOrders != null
            ? _getTransactionOrderSwapsUsecase.execute()
            : Future.value(
                const Ok<List<OrderSwapRecord>, TransactionFailure>([]),
              ),
      ).wait;
      if (walletResult case Err(:final failure)) return Err(failure);
      final walletTransactions =
          (walletResult as Ok<List<WalletTransaction>, TransactionFailure>)
              .value;
      final sessionValid = _exchange.currentSession == capturedSession;
      final order = !sessionValid
          ? null
          : switch (orderResult) {
              null => null,
              Ok(:final value) => value,
              Err(:final failure) => () {
                log.warning(
                  'Exchange enrichment unavailable: ${failure.runtimeType}',
                );
                return null;
              }(),
            };
      final payjoins = switch (payjoinResult) {
        Ok(:final value) => value,
        Err() => <PayjoinSession>[],
      };
      final swap = switch (swapResult) {
        Ok(:final value) => value,
        Err(:final failure) => () {
          log.warning(
            'Swap unavailable; continuing without it: '
            '${failure.runtimeType}',
          );
          return null;
        }(),
      };
      // Degrade to "no order swap" rather than fail the lookup, but say so,
      // so a broken swap store stays diagnosable.
      if (orderSwaps case Err(:final failure)) {
        log.warning(
          'Order swaps unavailable; continuing without them: '
          '${failure.runtimeType}',
        );
      }
      final resolvedOrderSwaps = switch (orderSwaps) {
        Ok(:final value) => value,
        Err() => const <OrderSwapRecord>[],
      };
      final orderSwap = resolvedOrderSwaps
          .where((candidate) => orderSwapReferencesTransaction(candidate, txId))
          .firstOrNull;

      if (walletTransactions.isNotEmpty) {
        return Ok(
          walletTransactions.map((walletTransaction) {
            // Both a send and a receive transaction can exist for the same txId,
            // so we take the one with the matching walletId.
            // A payjoin for this wallet's side of the transaction, if any.
            final payjoin = payjoins
                .where((pj) => pj.walletId == walletTransaction.walletId)
                .firstOrNull;

            return Transaction(
              walletTransaction: walletTransaction,
              swap: swap,
              orderSwap: orderSwap,
              payjoin: payjoin,
              order: order,
            );
          }).toList(),
        );
      } else if (swap != null) {
        return Ok([Transaction(swap: swap)]);
      } else if (orderSwap != null) {
        return Ok([Transaction(orderSwap: orderSwap)]);
      } else if (payjoins.isNotEmpty) {
        return Ok(
          payjoins.map((pj) => Transaction(payjoin: pj, order: order)).toList(),
        );
      } else if (order != null) {
        return Ok([Transaction(order: order)]);
      } else {
        // No txid in the message: the on-device log is shareable.
        log.warning('No transaction found for the requested txId');
        return const Err(TransactionNotFoundFailure());
      }
    } catch (e, st) {
      log.severe(
        message: 'Failed to load the transaction by txId',
        error: e,
        trace: st,
      );
      return Err(
        TransactionUnexpectedFailure('byTxId failed: ${e.runtimeType}'),
      );
    }
  }
}
