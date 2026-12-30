import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  const tip = 900000;

  group('scan freshness', () {
    test('does not claim to be caught up after header validation fails', () {
      for (final status in [
        SpHeaderValidationStatus.reconnecting,
        SpHeaderValidationStatus.failed,
        SpHeaderValidationStatus.invalidChain,
      ]) {
        final state = SpState(
          lastScannedHeight: tip,
          chainTip: tip,
          headerValidationStatus: status,
        );
        expect(state.isChainTipReliable, isFalse);
        expect(state.isCaughtUp, isFalse);
      }
    });

    test('resume start does not precede the supported floor', () {
      const state = SpState(lastScannedHeight: 10, minBirthdayHeight: 20);
      expect(state.nextScanStart, 20);
    });

    test('a cursor at the reliable tip is caught up', () {
      const state = SpState(lastScannedHeight: tip, chainTip: tip);
      expect(state.isCaughtUp, isTrue);
    });
  });

  group('SpState.isScanning', () {
    SpState stateWith(
      SpScanActivity activity, {
      int? lastScannedHeight = tip - 1,
    }) => SpState(
      lastScannedHeight: lastScannedHeight,
      chainTip: tip,
      scan: SpScanStatus(activity: activity),
    );

    test('a pass, a retry and a stop under way all show as scanning', () {
      for (final activity in [
        SpScanActivity.scanning,
        SpScanActivity.retrying,
        SpScanActivity.stopping,
      ]) {
        expect(stateWith(activity).isScanning, isTrue, reason: activity.name);
      }
    });

    test('no scanner, or one that only watches, does not', () {
      expect(stateWith(SpScanActivity.idle).isScanning, isFalse);
      expect(stateWith(SpScanActivity.watching).isScanning, isFalse);
    });

    test('a scanner that starts on a wallet behind the tip does', () {
      expect(stateWith(SpScanActivity.starting).isScanning, isTrue);
    });

    // The scanner starts on every return to the app; a synced wallet must not
    // flash a scan for it.
    test('a scanner that starts on a synced wallet does not', () {
      expect(
        stateWith(SpScanActivity.starting, lastScannedHeight: tip).isScanning,
        isFalse,
      );
    });

    // The app stops the scanner whenever it leaves the foreground. Coming
    // back within a moment must not show a scan being stopped.
    test('a scanner that stops on a synced wallet does not', () {
      expect(
        stateWith(SpScanActivity.stopping, lastScannedHeight: tip).isScanning,
        isFalse,
      );
    });

    test('a pass that is being stopped does, even at the tip', () {
      const state = SpState(
        lastScannedHeight: tip,
        chainTip: tip,
        scan: SpScanStatus(
          activity: SpScanActivity.stopping,
          phase: SpScanPhase.spend,
        ),
      );
      expect(state.isScanning, isTrue);
    });

    test('only a retry is a retry, only a stop is a stop', () {
      expect(stateWith(SpScanActivity.retrying).isRetryingScan, isTrue);
      expect(stateWith(SpScanActivity.scanning).isRetryingScan, isFalse);
      expect(stateWith(SpScanActivity.stopping).isStoppingScan, isTrue);
      expect(stateWith(SpScanActivity.scanning).isStoppingScan, isFalse);
    });
  });

  group('SpState.historyByDay', () {
    // Local time on purpose: the getter buckets by local calendar day, so the
    // fixtures are built from local DateTimes and the expected keys from local
    // midnight. Hardcoded epoch seconds would move across time zones.
    final may12 = DateTime(2024, 5, 12);
    final may13 = DateTime(2024, 5, 13);

    BigInt secondsAt(DateTime at) =>
        BigInt.from(at.millisecondsSinceEpoch ~/ 1000);

    SpPayment payment(
      String txid,
      DateTime? at, {
      SpPaymentStatus? status,
      int? height,
    }) => SpPayment(
      txid: txid,
      direction: SpPaymentDirection.receive,
      status:
          status ??
          (at == null ? SpPaymentStatus.unconfirmed : SpPaymentStatus.verified),
      amountSat: Sats.fromInt(1000),
      height: height,
      timestamp: at == null ? null : secondsAt(at),
    );

    final morning = payment('aa' * 32, DateTime(2024, 5, 12, 9));
    final evening = payment('bb' * 32, DateTime(2024, 5, 12, 17));
    final nextDay = payment('cc' * 32, DateTime(2024, 5, 13, 8));
    final pending = payment('dd' * 32, null);

    List<String> txidsOf(List<SpPayment>? payments) => [
      for (final item in payments ?? const <SpPayment>[]) item.txid,
    ];

    test('groups by local calendar day, newest day first', () {
      // Deliberately out of order: the getter owns the sorting.
      final grouped = SpState(history: [morning, nextDay, pending, evening])
          .historyByDay;

      expect(grouped.keys.toList(), [
        spPendingGroupKey,
        may13.millisecondsSinceEpoch,
        may12.millisecondsSinceEpoch,
      ]);
    });

    test('orders a day newest payment first', () {
      final grouped = SpState(history: [morning, evening]).historyByDay;

      expect(txidsOf(grouped[may12.millisecondsSinceEpoch]), [
        'bb' * 32,
        'aa' * 32,
      ]);
    });

    test('an unconfirmed payment goes to the pending group', () {
      final grouped = SpState(history: [nextDay, pending]).historyByDay;

      expect(grouped.keys.first, spPendingGroupKey);
      expect(txidsOf(grouped[spPendingGroupKey]), ['dd' * 32]);
      expect(txidsOf(grouped[may13.millisecondsSinceEpoch]), ['cc' * 32]);
    });

    test('an unconfirmed payment with a time still goes to pending', () {
      final seen = payment(
        'ee' * 32,
        DateTime(2024, 5, 13, 9),
        status: SpPaymentStatus.unconfirmed,
      );

      final grouped = SpState(history: [nextDay, seen]).historyByDay;

      expect(txidsOf(grouped[spPendingGroupKey]), ['ee' * 32]);
      expect(txidsOf(grouped[may13.millisecondsSinceEpoch]), ['cc' * 32]);
    });

    test('a confirmed payment with no time goes to verifying, not pending', () {
      final undated = [
        for (final status in [
          SpPaymentStatus.confirmedUnverified,
          SpPaymentStatus.verified,
          SpPaymentStatus.verifyFailed,
        ])
          payment('${status.index}' * 64, null, status: status, height: 800),
      ];

      final grouped = SpState(history: [nextDay, ...undated, pending])
          .historyByDay;

      expect(grouped.keys.toList(), [
        spPendingGroupKey,
        spVerifyingGroupKey,
        may13.millisecondsSinceEpoch,
      ]);
      expect(txidsOf(grouped[spPendingGroupKey]), ['dd' * 32]);
      expect(txidsOf(grouped[spVerifyingGroupKey]), hasLength(3));
    });

    test('orders the verifying group highest block first', () {
      final low = payment(
        '11' * 32,
        null,
        status: SpPaymentStatus.confirmedUnverified,
        height: 800,
      );
      final high = payment(
        '22' * 32,
        null,
        status: SpPaymentStatus.confirmedUnverified,
        height: 900,
      );

      final grouped = SpState(history: [low, high]).historyByDay;

      expect(txidsOf(grouped[spVerifyingGroupKey]), ['22' * 32, '11' * 32]);
    });

    test('an empty history gives an empty map', () {
      expect(SpState().historyByDay, isEmpty);
    });
  });
}
