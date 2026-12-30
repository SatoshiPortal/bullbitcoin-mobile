import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:silent/src/domain/silent_failure.dart';

enum SpHeaderValidationPhase { replay, initialSync }

/// A Silent Payments session event (scan progress, electrum push, backend
/// state). Domain mirror of the bwk `SpNotification` FFI union; the wire type
/// stays in `data/` behind `SpNotificationMapper`.
sealed class SpNotification {
  const SpNotification();

  /// Whether this event changed the coin set, so the balance moved with it.
  /// Scan progress and start do not; only events that add, spend or roll back
  /// a coin do.
  bool get affectsBalance => switch (this) {
    SpNewOutput() ||
    SpOutputSpent() ||
    SpElectrumTx() ||
    SpReorg() ||
    SpValidationFailed() ||
    SpScanCompleted() => true,
    SpScanStarting() ||
    SpScanStarted() ||
    SpScanReceiveProgress() ||
    SpScanSpendProgress() ||
    SpScanWaiting() ||
    SpScanStopped() ||
    SpScanFailed() ||
    SpBroadcasted() ||
    SpBroadcastFailed() ||
    SpElectrumDisconnected() ||
    SpElectrumConnected() ||
    SpHeaderCheckpointMismatch() ||
    SpPaymentHistoryUpdated() ||
    SpHeaderProgressStarted() ||
    SpHeaderProgress() ||
    SpHeaderProgressCompleted() ||
    SpHeaderProgressFailed() => false,
  };

  /// Whether this event reports header validation, which is replayed to a
  /// subscriber that joins mid-run.
  bool get isHeaderProgress => switch (this) {
    SpHeaderProgressStarted() ||
    SpHeaderProgress() ||
    SpHeaderProgressCompleted() ||
    SpHeaderProgressFailed() => true,
    SpScanStarting() ||
    SpScanStarted() ||
    SpScanReceiveProgress() ||
    SpScanSpendProgress() ||
    SpScanCompleted() ||
    SpScanWaiting() ||
    SpScanStopped() ||
    SpScanFailed() ||
    SpNewOutput() ||
    SpOutputSpent() ||
    SpBroadcasted() ||
    SpBroadcastFailed() ||
    SpElectrumTx() ||
    SpElectrumDisconnected() ||
    SpElectrumConnected() ||
    SpReorg() ||
    SpHeaderCheckpointMismatch() ||
    SpValidationFailed() ||
    SpPaymentHistoryUpdated() => false,
  };

  /// The chain tip this event reports, when it carries one. Completed and
  /// failed close a run without naming a height, so they report nothing.
  int? get headerTip => switch (this) {
    SpHeaderProgressStarted(:final end) || SpHeaderProgress(:final end) => end,
    SpHeaderProgressCompleted() ||
    SpHeaderProgressFailed() ||
    SpScanStarting() ||
    SpScanStarted() ||
    SpScanReceiveProgress() ||
    SpScanSpendProgress() ||
    SpScanCompleted() ||
    SpScanWaiting() ||
    SpScanStopped() ||
    SpScanFailed() ||
    SpNewOutput() ||
    SpOutputSpent() ||
    SpBroadcasted() ||
    SpBroadcastFailed() ||
    SpElectrumTx() ||
    SpElectrumDisconnected() ||
    SpElectrumConnected() ||
    SpReorg() ||
    SpHeaderCheckpointMismatch() ||
    SpValidationFailed() ||
    SpPaymentHistoryUpdated() => null,
  };

  /// Whether a scan is running once this event has been seen. Null when the
  /// event says nothing about it, so the caller keeps what it had.
  bool? get scanRunningAfter => switch (this) {
    SpScanStarted() => true,
    SpScanCompleted() ||
    SpScanWaiting() ||
    SpScanStopped() ||
    SpScanFailed() => false,
    SpScanStarting() ||
    SpScanReceiveProgress() ||
    SpScanSpendProgress() ||
    SpNewOutput() ||
    SpOutputSpent() ||
    SpBroadcasted() ||
    SpBroadcastFailed() ||
    SpElectrumTx() ||
    SpElectrumDisconnected() ||
    SpElectrumConnected() ||
    SpReorg() ||
    SpHeaderCheckpointMismatch() ||
    SpValidationFailed() ||
    SpPaymentHistoryUpdated() ||
    SpHeaderProgressStarted() ||
    SpHeaderProgress() ||
    SpHeaderProgressCompleted() ||
    SpHeaderProgressFailed() => null,
  };
}

/// What a server reported and the wallet's own check refused.
enum SpValidationFailureKind {
  /// A transaction is not in the block it was reported in.
  merkleProof,

  /// The funding transaction does not hold the silent payment output as
  /// reported.
  spOutput,

  /// Nothing spends the silent payment output reported spent.
  spSpend,
}

/// bwk started the scanner. It reports [SpScanStarted] once it knows the range
/// of its first pass, or [SpScanWaiting] when there is nothing to scan.
final class SpScanStarting extends SpNotification {
  const SpScanStarting();
}

final class SpScanStarted extends SpNotification {
  final int from;
  final int to;
  const SpScanStarted(this.from, this.to);
}

final class SpScanReceiveProgress extends SpNotification {
  final int current;
  final int end;
  const SpScanReceiveProgress(this.current, this.end);
}

final class SpScanSpendProgress extends SpNotification {
  final int current;
  final int end;
  const SpScanSpendProgress(this.current, this.end);
}

final class SpScanCompleted extends SpNotification {
  const SpScanCompleted();
}

/// The scanner has caught up with the Blindbit server, whose tip is [tip], and
/// watches for the next block. It scans it by itself when it arrives.
final class SpScanWaiting extends SpNotification {
  final int tip;
  const SpScanWaiting(this.tip);
}

final class SpScanStopped extends SpNotification {
  const SpScanStopped();
}

final class SpScanFailed extends SpNotification {
  final SilentFailure failure;
  const SpScanFailed(this.failure);
}

final class SpNewOutput extends SpNotification {
  final String outpoint;
  final Sats amountSat;
  const SpNewOutput(this.outpoint, this.amountSat);
}

final class SpOutputSpent extends SpNotification {
  final String outpoint;
  const SpOutputSpent(this.outpoint);
}

final class SpBroadcasted extends SpNotification {
  final String txid;
  const SpBroadcasted(this.txid);
}

final class SpBroadcastFailed extends SpNotification {
  final String message;
  const SpBroadcastFailed(this.message);
}

final class SpElectrumTx extends SpNotification {
  final SpCoinSource kind;
  final String txid;
  final Sats amountSat;
  final int? height;
  const SpElectrumTx({
    required this.kind,
    required this.txid,
    required this.amountSat,
    this.height,
  });
}

final class SpElectrumDisconnected extends SpNotification {
  const SpElectrumDisconnected();
}

final class SpReorg extends SpNotification {
  final int forkHeight;
  const SpReorg(this.forkHeight);
}

final class SpHeaderCheckpointMismatch extends SpNotification {
  const SpHeaderCheckpointMismatch();
}

final class SpElectrumConnected extends SpNotification {
  const SpElectrumConnected();
}

/// A server reported something the wallet's own check refused. [subject] is
/// the txid for a merkle proof and the outpoint for an output or a spend.
final class SpValidationFailed extends SpNotification {
  final SpValidationFailureKind kind;
  final String subject;
  const SpValidationFailed(this.kind, this.subject);
}

final class SpPaymentHistoryUpdated extends SpNotification {
  const SpPaymentHistoryUpdated();
}

final class SpHeaderProgressStarted extends SpNotification {
  final SpHeaderValidationPhase phase;
  final int start;
  final int end;
  const SpHeaderProgressStarted({
    required this.phase,
    required this.start,
    required this.end,
  });
}

final class SpHeaderProgress extends SpNotification {
  final SpHeaderValidationPhase phase;
  final int current;
  final int end;
  const SpHeaderProgress({
    required this.phase,
    required this.current,
    required this.end,
  });
}

final class SpHeaderProgressCompleted extends SpNotification {
  final SpHeaderValidationPhase phase;
  const SpHeaderProgressCompleted(this.phase);
}

final class SpHeaderProgressFailed extends SpNotification {
  final SpHeaderValidationPhase phase;
  const SpHeaderProgressFailed(this.phase);
}
