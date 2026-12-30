import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/silent_failure.dart';

/// The two phases of a scan pass, reported separately by bwk: the receive
/// (output) scan, then the spend (input) sweep.
enum SpScanPhase { receive, spend }

enum SpScanActivity {
  /// No scanner is running: scanning is off, or the app is not in front.
  idle,

  /// bwk started the scanner and has not said yet what there is to scan.
  starting,

  /// A pass over the blocks the wallet is behind by is running.
  scanning,

  /// The scanner has caught up with the server and watches for the next block.
  watching,

  /// The scanner ended on a failure and is started again shortly.
  retrying,

  /// A stop was asked for and the scanner has not ended yet.
  stopping,
}

/// What the scanner is doing, as one value.
///
/// The repository keeps it from bwk's scan notifications and hands the current
/// value to every new listener, so a screen that opens mid-scan shows the same
/// thing as one that was open all along.
final class SpScanStatus {
  final SpScanActivity activity;

  /// The phase of the pass, and the blocks it covers. Kept while the scanner
  /// retries or stops, so the progress shown does not drop to nothing.
  final SpScanPhase? phase;
  final int? from;
  final int? to;
  final int? current;

  /// When the pass began. bwk does not report it.
  final DateTime? startedAt;

  /// Why the scanner ended, while [SpScanActivity.retrying].
  final SilentFailure? failure;

  const SpScanStatus({
    required this.activity,
    this.phase,
    this.from,
    this.to,
    this.current,
    this.startedAt,
    this.failure,
  });

  static const idle = SpScanStatus(activity: SpScanActivity.idle);

  /// The status once the scanner has reported [notification], or this one when
  /// the notification says nothing about the scan.
  ///
  /// [stillWanted] is whether the scanner should be running: scanning is on and
  /// the app is in front. A scanner that fails while it is wanted is retried;
  /// one that fails otherwise has simply ended.
  SpScanStatus after(
    SpNotification notification, {
    required DateTime now,
    required bool stillWanted,
  }) => switch (notification) {
    // A retry that has not reached the server yet still shows as retrying,
    // with the progress of the pass that failed. A stop asked for within the
    // moment of the start is not undone by bwk confirming that start.
    SpScanStarting() =>
      activity == SpScanActivity.retrying || activity == SpScanActivity.stopping
          ? this
          : const SpScanStatus(activity: SpScanActivity.starting),
    SpScanStarted(:final from, :final to) => _passStarted(from, to, now),
    SpScanReceiveProgress(:final current, :final end) => SpScanStatus(
      activity: _whileRunning,
      phase: SpScanPhase.receive,
      from: from,
      to: end,
      current: current,
      startedAt: startedAt,
    ),
    // The spend pass has its own range: its bar starts again from the first
    // block it reports.
    SpScanSpendProgress(:final current, :final end) => SpScanStatus(
      activity: _whileRunning,
      phase: SpScanPhase.spend,
      from: phase == SpScanPhase.spend ? from : current,
      to: end,
      current: current,
      startedAt: startedAt,
    ),
    SpScanCompleted() => SpScanStatus(activity: _whenCaughtUp, to: to),
    SpScanWaiting(:final tip) => SpScanStatus(activity: _whenCaughtUp, to: tip),
    SpScanStopped() => idle,
    SpScanFailed(:final failure) =>
      stillWanted && activity != SpScanActivity.stopping
          ? SpScanStatus(
              activity: SpScanActivity.retrying,
              phase: phase,
              from: from,
              to: to,
              current: current,
              startedAt: startedAt,
              failure: failure,
            )
          : idle,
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
    SpHeaderProgressFailed() => this,
  };

  // A requested stop stays visible until the scanner reports that it ended.
  SpScanActivity get _whileRunning => activity == SpScanActivity.stopping
      ? SpScanActivity.stopping
      : SpScanActivity.scanning;

  SpScanActivity get _whenCaughtUp => activity == SpScanActivity.stopping
      ? SpScanActivity.stopping
      : SpScanActivity.watching;

  /// A pass that follows a failure resumes where the failed one stopped: it is
  /// the same catch-up, so the range and the start time carry on.
  SpScanStatus _passStarted(int from, int to, DateTime now) {
    final previousFrom = this.from;
    final resumes =
        activity == SpScanActivity.retrying &&
        phase == SpScanPhase.receive &&
        previousFrom != null &&
        previousFrom <= from;
    return SpScanStatus(
      activity: _whileRunning,
      phase: SpScanPhase.receive,
      from: resumes ? previousFrom : from,
      to: to,
      current: from,
      startedAt: resumes ? startedAt : now,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SpScanStatus &&
      other.activity == activity &&
      other.phase == phase &&
      other.from == from &&
      other.to == to &&
      other.current == current &&
      other.startedAt == startedAt &&
      other.failure == failure;

  @override
  int get hashCode =>
      Object.hash(activity, phase, from, to, current, startedAt, failure);

  @override
  String toString() =>
      'SpScanStatus(${activity.name}, phase: ${phase?.name}, '
      '$from..$to at $current)';
}
