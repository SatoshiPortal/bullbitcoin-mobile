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
    SpScanCompleted() => true,
    SpScanStarting() ||
    SpScanStarted() ||
    SpScanReceiveProgress() ||
    SpScanSpendProgress() ||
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
    SpPaymentHistoryUpdated() => null,
  };

  /// Whether a scan is running once this event has been seen. Null when the
  /// event says nothing about it, so the caller keeps what it had.
  bool? get scanRunningAfter => switch (this) {
    SpScanStarted() => true,
    SpScanCompleted() || SpScanStopped() || SpScanFailed() => false,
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
    SpPaymentHistoryUpdated() ||
    SpHeaderProgressStarted() ||
    SpHeaderProgress() ||
    SpHeaderProgressCompleted() ||
    SpHeaderProgressFailed() => null,
  };
}

/// bwk accepted a scan but has not reported it yet: it sends [SpScanStarted]
/// only once it knows the range. Raised by the repository, not by bwk, so a
/// screen that opens in between shows the scan as starting instead of idle.
final class SpScanStarting extends SpNotification {
  const SpScanStarting();
}

final class SpScanStarted extends SpNotification {
  final int from;
  final int to;

  /// When the scan started, so a screen that joins later shows the real
  /// elapsed time. bwk does not report it; the repository stamps it.
  final DateTime? startedAt;
  const SpScanStarted(this.from, this.to, {this.startedAt});
}

final class SpScanReceiveProgress extends SpNotification {
  final int current;
  final int end;
  const SpScanReceiveProgress(this.current, this.end);
}

final class SpScanSpendProgress extends SpNotification {
  final int current;
  final int end;

  /// Where the spend phase began, so a screen that joins later keeps the same
  /// progress bar. bwk does not report it; the repository stamps it.
  final int? from;
  const SpScanSpendProgress(this.current, this.end, {this.from});
}

final class SpScanCompleted extends SpNotification {
  const SpScanCompleted();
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
