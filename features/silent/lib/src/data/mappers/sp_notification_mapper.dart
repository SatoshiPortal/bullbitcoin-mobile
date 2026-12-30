import 'package:primitives/primitives.dart';
import 'package:silent/src/data/mappers/sp_coin_mapper.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:rust_bindings/bwk.dart' as bwk;

/// Maps the bwk FFI `SpNotification` union into the domain [SpNotification].
abstract final class SpNotificationMapper {
  static SpHeaderValidationPhase _headerPhaseToDomain(
    bwk.HeaderProgressPhase phase,
  ) => switch (phase) {
    bwk.HeaderProgressPhase.replay => SpHeaderValidationPhase.replay,
    bwk.HeaderProgressPhase.initialSync => SpHeaderValidationPhase.initialSync,
  };

  /// bwk reports every scan failure as text. Its Blindbit client prefixes a
  /// failed request (no network, timeout, error status) or a dropped response
  /// with these, so those read as the server being out of reach.
  static SilentFailure _scanFailure(String message) =>
      message.startsWith('HTTP GET failed:') ||
          message.startsWith('failed to read response body:')
      ? SilentBackendUnreachable(message)
      : SilentUnexpected(message);

  static SpNotification toDomain(bwk.SpNotification n) => switch (n) {
    bwk.SpNotification_ScanStarting() => const SpScanStarting(),
    bwk.SpNotification_ScanWaiting(:final tipHeight) => SpScanWaiting(
      tipHeight,
    ),
    bwk.SpNotification_ScanStarted(:final from, :final to) => SpScanStarted(
      from,
      to,
    ),
    bwk.SpNotification_ScanReceiveProgress(:final current, :final end) =>
      SpScanReceiveProgress(current, end),
    bwk.SpNotification_ScanSpendProgress(:final current, :final end) =>
      SpScanSpendProgress(current, end),
    bwk.SpNotification_ScanCompleted() => const SpScanCompleted(),
    bwk.SpNotification_ScanStopped() => const SpScanStopped(),
    bwk.SpNotification_ScanFailed(:final message, :final noValidatedHeader) =>
      SpScanFailed(
        // The header chain comes from electrum, so a scan that found no
        // validated header could not reach it.
        noValidatedHeader
            ? SilentBackendUnreachable(message)
            : _scanFailure(message),
      ),
    bwk.SpNotification_NewOutput(:final outpoint, :final amountSat) =>
      SpNewOutput(outpoint, Sats(amountSat)),
    bwk.SpNotification_OutputSpent(:final outpoint) => SpOutputSpent(outpoint),
    bwk.SpNotification_Broadcasted(:final txid) => SpBroadcasted(txid),
    bwk.SpNotification_BroadcastFailed(:final message) => SpBroadcastFailed(
      message,
    ),
    bwk.SpNotification_ElectrumTx(
      :final kind,
      :final txid,
      :final amountSat,
      :final height,
    ) =>
      SpElectrumTx(
        kind: SpCoinMapper.sourceToDomain(kind),
        txid: txid,
        amountSat: Sats(amountSat),
        height: height,
      ),
    bwk.SpNotification_HeaderProgressStarted(
      :final phase,
      :final start,
      :final end,
    ) =>
      SpHeaderProgressStarted(
        phase: _headerPhaseToDomain(phase),
        start: start,
        end: end,
      ),
    bwk.SpNotification_HeaderProgress(
      :final phase,
      :final current,
      :final end,
    ) =>
      SpHeaderProgress(
        phase: _headerPhaseToDomain(phase),
        current: current,
        end: end,
      ),
    bwk.SpNotification_HeaderProgressCompleted(:final phase) =>
      SpHeaderProgressCompleted(_headerPhaseToDomain(phase)),
    bwk.SpNotification_HeaderProgressFailed(:final phase) =>
      SpHeaderProgressFailed(_headerPhaseToDomain(phase)),
    bwk.SpNotification_PaymentHistoryUpdated() =>
      const SpPaymentHistoryUpdated(),
    bwk.SpNotification_ElectrumDisconnected() => const SpElectrumDisconnected(),
    bwk.SpNotification_Reorg(:final forkHeight) => SpReorg(forkHeight),
    bwk.SpNotification_HeaderCheckpointMismatch() =>
      const SpHeaderCheckpointMismatch(),
    bwk.SpNotification_ElectrumConnected() => const SpElectrumConnected(),
    bwk.SpNotification_ValidationFailed(:final kind, :final subject) =>
      SpValidationFailed(switch (kind) {
        bwk.SpValidationFailureKind.merkleProof =>
          SpValidationFailureKind.merkleProof,
        bwk.SpValidationFailureKind.spOutput =>
          SpValidationFailureKind.spOutput,
        bwk.SpValidationFailureKind.spSpend => SpValidationFailureKind.spSpend,
      }, subject),
  };
}
