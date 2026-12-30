import 'package:silent/src/domain/sp_scan_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const tip = 900000;

  group('spAutoScanMaxBlocksBehind', () {
    test('is a month of blocks at mainnet pace', () {
      expect(spAutoScanMaxBlocksBehind, 4320);
    });
  });

  group('SpScanPolicy validation', () {
    test('rejects a negative cursor', () {
      expect(
        () => SpScanPolicy(lastScannedHeight: -1, chainTip: tip),
        throwsArgumentError,
      );
    });

    test('rejects a negative tip', () {
      expect(
        () => SpScanPolicy(lastScannedHeight: 1, chainTip: -1),
        throwsArgumentError,
      );
    });
  });

  group('SpScanPolicy.lastScannedEstimate', () {
    final now = DateTime(2026, 12, 2, 12);

    test('is null without a cursor or a tip', () {
      expect(
        SpScanPolicy(
          lastScannedHeight: null,
          chainTip: tip,
        ).lastScannedEstimate(now: now),
        isNull,
      );
      expect(
        SpScanPolicy(
          lastScannedHeight: tip,
          chainTip: null,
        ).lastScannedEstimate(now: now),
        isNull,
      );
    });

    test('is now for a wallet at the tip', () {
      expect(
        SpScanPolicy(
          lastScannedHeight: tip,
          chainTip: tip,
        ).lastScannedEstimate(now: now),
        now,
      );
    });

    test('goes back ten minutes a block', () {
      expect(
        SpScanPolicy(
          lastScannedHeight: tip - 6,
          chainTip: tip,
        ).lastScannedEstimate(now: now),
        now.subtract(const Duration(hours: 1)),
      );
    });
  });
}
