import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  group('SilentBalance', () {
    test('accepts a unified total above the confirmed part', () {
      final balance = SilentBalance(
        confirmedSat: Sats.fromInt(1000),
        totalUnifiedSat: Sats.fromInt(1500),
        spendableSat: Sats.fromInt(1500),
      );

      expect(balance.confirmedSat, Sats.fromInt(1000));
      expect(balance.totalUnifiedSat, Sats.fromInt(1500));
    });

    test('accepts a unified total equal to the confirmed part', () {
      final balance = SilentBalance(
        confirmedSat: Sats.fromInt(1000),
        totalUnifiedSat: Sats.fromInt(1000),
        spendableSat: Sats.fromInt(1000),
      );

      expect(balance.totalUnifiedSat, balance.confirmedSat);
    });

    test('accepts a zero balance', () {
      final balance = SilentBalance(
        confirmedSat: Sats.zero,
        totalUnifiedSat: Sats.zero,
        spendableSat: Sats.zero,
      );

      expect(balance.totalUnifiedSat, Sats.zero);
    });

    test('accepts a unified total below the confirmed part', () {
      // Nothing cross-checks the figures: rejecting a mismatch would fail the
      // whole session snapshot over a balance anomaly.
      final balance = SilentBalance(
        confirmedSat: Sats.fromInt(1000),
        totalUnifiedSat: Sats.fromInt(999),
        spendableSat: Sats.fromInt(999),
      );

      expect(balance.confirmedSat, Sats.fromInt(1000));
      expect(balance.totalUnifiedSat, Sats.fromInt(999));
    });
  });
}
