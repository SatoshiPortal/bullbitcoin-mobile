import 'package:sync/sync.dart'
    show
        SignedPsbt,
        SignedTransaction,
        SpendOwner,
        SpendReceipt,
        SyncFailure,
        SyncBusyFailure,
        SyncClosedFailure,
        SyncConnectionFailure,
        SyncInvalidTransactionFailure,
        SyncNeedsRepairFailure,
        SyncNotFoundFailure,
        SyncProtectedInputsFailure,
        SyncSpendBlockedFailure,
        SyncUnsupportedNetworkFailure,
        UnsignedSpend;

import 'dart:typed_data';

import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:primitives/primitives.dart';

final class AppPayjoinBlockchainAdapter implements PayjoinBlockchainPort {
  final Future<Result<SpendReceipt, SyncFailure>> Function(
    String walletId,
    SignedTransaction transaction, {
    required Network network,
    UnsignedSpend? built,
    SpendOwner? owner,
    String? replacing,
  })
  _broadcast;
  final Future<Result<String, SyncFailure>> Function(
    List<int> transaction, {
    required BitcoinNetwork network,
  })
  _broadcastImportedBitcoin;
  // Pacing between two attempts on a busy wallet; tests shorten it.
  final Duration busyRetryDelay;
  static const _busyAttempts = 5;

  const AppPayjoinBlockchainAdapter(
    this._broadcast, {
    required this._broadcastImportedBitcoin,
    this.busyRetryDelay = const Duration(milliseconds: 250),
  });

  @override
  Future<void> broadcastTransaction({
    required BitcoinNetwork network,
    required Uint8List transaction,
  }) async {
    // A receiver fallback comes from its counterparty. It has no local
    // wallet generation, but still goes through the global freeze authority.
    final result = await _broadcastImportedBitcoin(
      transaction,
      network: network,
    );
    if (result case Err(
      failure: SyncProtectedInputsFailure() ||
          SyncNeedsRepairFailure() ||
          SyncNotFoundFailure(),
    )) {
      throw const PayjoinSpendBlockedException(busy: false);
    }
    if (result case Err(failure: SyncBusyFailure())) {
      throw const PayjoinSpendBlockedException(busy: true);
    }
    if (result case Err(:final failure)) {
      throw Exception('Payjoin raw broadcast failed: ${failure.logCode}');
    }
  }

  /// Through `wallet.tx.broadcast`, as session [sessionId]: the only one
  /// that may spend the inputs it reserved.
  @override
  Future<void> broadcastPsbt({
    required String walletId,
    required String sessionId,
    required BitcoinNetwork network,
    required String psbt,
  }) async {
    final result = await _broadcastWhenFree(
      walletId,
      SignedPsbt(psbt),
      network: network,
      owner: SpendOwner(protocol: 'payjoin', session: sessionId),
    );
    switch (result) {
      case Ok():
        // Accepted, durably recorded or not (if not durable, the wallet is
        // marked needsSync until reconciled). Never a failure for the fallback.
        return;
      case Err(failure: SyncSpendBlockedFailure()):
        throw const PayjoinSpendBlockedException();
      case Err(failure: SyncBusyFailure()):
        throw const PayjoinSpendBlockedException(busy: true);
      // Refused before any server was contacted, or no server reachable
      // before the send: a connection lost after it is an unknown outcome.
      case Err(failure: SyncConnectionFailure()) ||
          Err(failure: SyncProtectedInputsFailure()) ||
          Err(failure: SyncNotFoundFailure()) ||
          Err(failure: SyncInvalidTransactionFailure()) ||
          Err(failure: SyncClosedFailure()) ||
          Err(failure: SyncUnsupportedNetworkFailure()):
        throw const PayjoinBroadcastNotAttemptedException();
      // A server may have relayed it: the outcome stays unknown.
      case Err(:final failure):
        throw StateError('Payjoin broadcast outcome: ${failure.logCode}');
    }
  }

  /// A busy refusal is answered before any server is contacted: the writer
  /// lock held by a sync, which the attempt already waited a second for, or a
  /// read that refused at once. A few paced attempts outlast a routine sync
  /// instead of pausing a signed proposal.
  Future<Result<SpendReceipt, SyncFailure>> _broadcastWhenFree(
    String walletId,
    SignedPsbt psbt, {
    required BitcoinNetwork network,
    required SpendOwner owner,
  }) async {
    for (var attempt = 1; ; attempt++) {
      final result = await _broadcast(
        walletId,
        psbt,
        network: network,
        owner: owner,
      );
      if (result case Err(failure: SyncBusyFailure())
          when attempt < _busyAttempts) {
        await Future<void>.delayed(busyRetryDelay * attempt);
        continue;
      }
      return result;
    }
  }
}
