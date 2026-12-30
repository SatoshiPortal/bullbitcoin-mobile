import 'dart:collection';

import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/sp_blindbit_lag.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'sp_state.freezed.dart';

/// `reconnecting` is a transient initial-sync failure the cubit is retrying.
/// `failed` means the retries ran out, or the stored chain itself is bad.
/// `invalidChain` means the Electrum server serves a chain that contradicts the
/// checkpoint: retrying the same server fails the same way, so only switching
/// server helps.
enum SpHeaderValidationStatus {
  idle,
  validating,
  reconnecting,
  valid,
  failed,
  invalidChain,
}

@freezed
sealed class SpState with _$SpState {
  const factory SpState({
    SilentFailure? error,
    @Default(false) bool isLoading,

    // Wallet data (populated in load()). Domain types only.
    SilentBalance? balance,
    @Default('') String spAddress,
    // Last taproot address revealed via an explicit "generate" action.
    // Empty until the user taps generate; each tap reveals a fresh address
    // (never re-displays a prior one, no address reuse).
    @Default('') String taprootReceiveAddress,
    @Default(false) bool isGeneratingAddress,
    // True while a revoke is tearing the wallet down, so the screens can block
    // the actions (a backend-config save) that would run a second teardown
    // against the same session.
    @Default(false) bool isRevoking,
    @Default([]) List<SpPayment> history,
    @Default([]) List<SpCoin> coins,
    BitcoinNetwork? network,

    // What the scanner is doing, as the repository reports it.
    @Default(SpScanStatus.idle) SpScanStatus scan,
    // Estimated seconds remaining (null until the estimator warms up).
    int? scanEtaSecs,
    // Total duration of the just-finished scan; shown on the post-scan view.
    int? scanLastDurationSecs,
    int? lastScannedHeight,
    // Chain tip + earliest scannable height; bound the start-height chooser.
    int? chainTip,
    int? minBirthdayHeight,
    // The wallet's recorded birthday; the chooser starts there when known.
    int? birthdayHeight,
    // The Blindbit tip the scanner last reported, against the header tip at
    // that moment; null until it reports one.
    SpBlindbitLag? blindbitLag,
    // Whether scanning is on: the scanner runs whenever the app is in front.
    @Default(true) bool isAutoScanEnabled,
    @Default(SpHeaderValidationStatus.idle)
    SpHeaderValidationStatus headerValidationStatus,
    SpHeaderValidationPhase? headerValidationPhase,
    int? headerValidationFrom,
    int? headerValidationTo,
    int? headerValidationCurrent,
  }) = _SpState;
  const SpState._();

  Sats get totalBalance => balance?.totalUnifiedSat ?? Sats.zero;

  /// True while the wallet is catching up: a pass runs, or is being retried or
  /// stopped. The screens then show its progress and nothing else.
  ///
  /// A scanner that starts, stops or watches on a wallet already at the tip is
  /// not that: there is nothing to catch up on, and the app starts and stops
  /// it every time it comes to the front or leaves it.
  bool get isScanning => switch (scan.activity) {
    SpScanActivity.scanning || SpScanActivity.retrying => true,
    SpScanActivity.starting ||
    SpScanActivity.stopping => scan.phase != null || !isCaughtUp,
    SpScanActivity.idle || SpScanActivity.watching => false,
  };

  /// The scanner ended on a failure and is started again shortly.
  bool get isRetryingScan => scan.activity == SpScanActivity.retrying;
  bool get isStoppingScan => scan.activity == SpScanActivity.stopping;

  /// Which phase the current pass is in (receive then spend); null before the
  /// scanner has reported one.
  SpScanPhase? get scanPhase => scan.phase;
  DateTime? get scanStartTime => scan.startedAt;
  int? get scanFrom => scan.from;
  int? get scanTo => scan.to;
  int? get scanCurrent => scan.current;

  bool get hasScanProgress =>
      scanFrom != null && scanCurrent != null && scanTo != null;

  double get scanProgress =>
      // A phase's current can briefly sit outside [from, to] at a transition,
      // so the shared helper clamps.
      blockRangeProgress(from: scanFrom, current: scanCurrent, to: scanTo);

  /// True once a scan has recorded progress; the chooser is only offered before
  /// the first scan.
  bool get hasScannedBefore => lastScannedHeight != null;

  /// Height the next resume scan would begin at, within the supported range.
  int? get nextScanStart {
    final last = lastScannedHeight;
    if (last == null) return null;
    final floor = minBirthdayHeight;
    return floor != null && last < floor ? floor : last + 1;
  }

  /// True when the scanner stops well below the header tip because the
  /// Blindbit server is behind.
  bool get isBlindbitBehind => blindbitLag?.isBehind ?? false;

  bool get isChainTipReliable =>
      chainTip != null &&
      headerValidationStatus != SpHeaderValidationStatus.reconnecting &&
      headerValidationStatus != SpHeaderValidationStatus.failed &&
      headerValidationStatus != SpHeaderValidationStatus.invalidChain;

  /// True when the cursor has reached a reliable tip and the server is not behind.
  bool get isCaughtUp {
    final next = nextScanStart;
    final tip = chainTip;
    return !isBlindbitBehind &&
        isChainTipReliable &&
        next != null &&
        tip != null &&
        next > tip;
  }

  /// History grouped by day, newest day first and newest payment first inside
  /// each group, keyed by the day's epoch milliseconds. Unconfirmed payments go
  /// to [spPendingGroupKey], confirmed ones bwk has not dated yet to
  /// [spVerifyingGroupKey], both above every real day.
  Map<int, List<SpPayment>> get historyByDay {
    final grouped = <int, List<SpPayment>>{};

    for (final payment in history) {
      grouped.putIfAbsent(_groupKey(payment), () => []).add(payment);
    }

    for (final payments in grouped.values) {
      payments.sort(_newestFirst);
    }

    final sorted = SplayTreeMap<int, List<SpPayment>>.from(
      grouped,
      (a, b) => b.compareTo(a),
    );
    return LinkedHashMap<int, List<SpPayment>>.from(sorted);
  }

  int _groupKey(SpPayment payment) {
    final timestamp = payment.timestamp;
    if (payment.status == SpPaymentStatus.unconfirmed) return spPendingGroupKey;
    // Confirmed, but its block header is not stored yet; bwk fills the time
    // later and sends PaymentHistoryUpdated.
    if (timestamp == null) return spVerifyingGroupKey;
    return _dayStart(_paymentDate(timestamp));
  }

  /// Newest time first, then highest block first for payments without a time.
  int _newestFirst(SpPayment a, SpPayment b) {
    final byTime = (b.timestamp ?? BigInt.zero).compareTo(
      a.timestamp ?? BigInt.zero,
    );
    if (byTime != 0) return byTime;
    return (b.height ?? 0).compareTo(a.height ?? 0);
  }

  int _dayStart(DateTime date) =>
      DateTime(date.year, date.month, date.day).millisecondsSinceEpoch;

  DateTime _paymentDate(BigInt timestamp) =>
      DateTime.fromMillisecondsSinceEpoch(timestamp.toInt() * _millisPerSecond);

  double get headerValidationProgress => blockRangeProgress(
    from: headerValidationFrom,
    current: headerValidationCurrent,
    to: headerValidationTo,
  );
}

/// Max milliseconds value for [DateTime], the group key of unconfirmed
/// payments, so they sort above every real day.
const int spPendingGroupKey = 8640000000000000;

/// Group key of confirmed payments with no time yet, right below pending.
const int spVerifyingGroupKey = spPendingGroupKey - 1;

const int _millisPerSecond = 1000;

/// Fraction of an inclusive block range `[from, to]` that `current` covers.
///
/// Inclusive on purpose: reaching the first block of a range is progress, so a
/// just-started scan reads above zero rather than sitting at 0% until the
/// second block. Returns 0 when the range is unknown or empty, and clamps, so a
/// `current` that briefly steps outside the range at a phase transition can
/// never render a negative or past-100% bar.
double blockRangeProgress({
  required int? from,
  required int? current,
  required int? to,
}) {
  if (from == null || to == null || to < from) return 0;
  // Inclusive, so a single-block range is 1 and never divides by zero.
  final total = to - from + 1;
  final done = (current ?? from) - from + 1;
  return (done / total).clamp(0.0, 1.0);
}
