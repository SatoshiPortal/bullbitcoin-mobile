import 'package:primitives/primitives.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/swap_store.dart';
import 'package:swaps/src/log.dart';

/// One log line summarizing stored swaps by bounded counts and states, so a
/// user log export shows stuck-swap presence without leaking swap IDs,
/// key indices, wallet IDs, or TXIDs.
class LogSwapCensusUsecase {
  final SwapStore _store;

  const LogSwapCensusUsecase(this._store);

  Future<void> execute() async {
    final swaps = switch (await _store.all()) {
      Ok(:final value) => value,
      Err(:final failure) => () {
        swapsLog.warning(
          'SWAPS: op=swap_census failed category=${_failureCategory(failure)}',
        );
        return null;
      }(),
    };
    if (swaps == null) return;

    final unresolved = [
      for (final s in swaps)
        if (!s.status.isTerminal ||
            (s.status == SwapStatus.completed &&
                switch (s) {
                  LnReceiveSwap() =>
                    s.receiveTxid == null && !s.wasDirectPayment,
                  ChainSwap() => s.receiveTxid == null && s.refundTxid == null,
                  LnSendSwap() => false,
                }))
          s,
    ];

    if (unresolved.isEmpty) {
      swapsLog.fine('SWAPS: op=swap_census total=${swaps.length} unresolved=0');
    } else {
      final stateCounts = <String, int>{};
      var withSend = 0;
      var withRecv = 0;
      var withRefund = 0;

      for (final s in unresolved) {
        final key = '${s.type.name}.${s.status.name}';
        stateCounts[key] = (stateCounts[key] ?? 0) + 1;

        final hasSend = switch (s) {
          LnSendSwap(:final sendTxid) => sendTxid != null,
          ChainSwap(:final sendTxid) => sendTxid != null,
          LnReceiveSwap() => false,
        };
        final hasRecv = switch (s) {
          LnReceiveSwap(:final receiveTxid) => receiveTxid != null,
          ChainSwap(:final receiveTxid) => receiveTxid != null,
          LnSendSwap() => false,
        };
        final hasRefund = switch (s) {
          LnSendSwap(:final refundTxid) => refundTxid != null,
          ChainSwap(:final refundTxid) => refundTxid != null,
          LnReceiveSwap() => false,
        };

        if (hasSend) withSend++;
        if (hasRecv) withRecv++;
        if (hasRefund) withRefund++;
      }

      final sortedStates = (stateCounts.keys.toList()..sort())
          .map((k) => '$k=${stateCounts[k]}')
          .join(',');

      swapsLog.fine(
        'SWAPS: op=swap_census total=${swaps.length} '
        'unresolved=${unresolved.length} '
        'states=$sortedStates '
        'txPresence=send=$withSend,recv=$withRecv,refund=$withRefund',
      );
    }
    await swapsLog.flush();
  }

  static String _failureCategory(SwapsFailure failure) => switch (failure) {
    SwapsNetworkFailure() => 'network',
    SwapsStorageFailure() => 'storage',
    SwapsInvalidLockupFailure() => 'invalid_lockup',
    SwapsRefundNotFinalFailure() => 'timelock',
    SwapsLockupNotVisibleFailure() => 'lockup_not_visible',
    SwapsServerLockupSpentFailure() => 'server_lockup_spent',
    SwapsAuthorizationFailure() => 'authorization',
    SwapsBusyFailure() => 'busy',
    SwapsMasterKeyUnavailableFailure() => 'master_key_unavailable',
    SwapsNotRestorableFailure() => 'not_restorable',
    SwapsBoltzUnavailableFailure() => 'boltz_unavailable',
    SwapsBoltzCreationUnconfirmedFailure() => 'creation_unconfirmed',
    SwapsInvoiceExpiryTooShortFailure() => 'invoice_expiry',
    SwapsBoltzRejectedFailure() => 'boltz_rejected',
    SwapsAmountOutOfLimitsFailure() => 'amount_limits',
    SwapsUnexpectedFailure() => 'unexpected',
    SwapsUnsupportedNetworkFailure() ||
    SwapsInvalidServerFailure() ||
    SwapsInvalidAutoSwapSettingsFailure() ||
    AutoswapFailure() => 'unknown',
  };
}

class SwapsCensusException implements Exception {
  final String reason;

  const SwapsCensusException(this.reason);
}
