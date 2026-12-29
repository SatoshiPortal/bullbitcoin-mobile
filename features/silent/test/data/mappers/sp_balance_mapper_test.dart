import 'package:silent/src/data/mappers/sp_balance_mapper.dart';
import 'package:rust_bindings/bwk.dart' as bwk;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  group('SpBalanceMapper.toDomain', () {
    test('wraps every amount in Sats', () {
      final balance = SpBalanceMapper.toDomain(
        bwk.SpBalanceView(
          confirmedSat: BigInt.from(1000),
          totalUnifiedSat: BigInt.from(2500),
          spendableSat: BigInt.from(1800),
          lastScannedHeight: 800000,
        ),
      );

      expect(balance.confirmedSat, Sats.fromInt(1000));
      expect(balance.totalUnifiedSat, Sats.fromInt(2500));
      expect(balance.spendableSat, Sats.fromInt(1800));
    });

    test('maps an empty balance', () {
      final balance = SpBalanceMapper.toDomain(
        bwk.SpBalanceView(
          confirmedSat: BigInt.zero,
          totalUnifiedSat: BigInt.zero,
          spendableSat: BigInt.zero,
        ),
      );

      expect(balance.confirmedSat, Sats.zero);
      expect(balance.totalUnifiedSat, Sats.zero);
    });

    test('maps a unified total below the confirmed part unchanged', () {
      // Nothing cross-checks the figures: failing here would fail the session
      // snapshot that builds the balance.
      final balance = SpBalanceMapper.toDomain(
        bwk.SpBalanceView(
          confirmedSat: BigInt.from(2000),
          totalUnifiedSat: BigInt.from(1000),
          spendableSat: BigInt.from(1000),
        ),
      );

      expect(balance.confirmedSat, Sats.fromInt(2000));
      expect(balance.totalUnifiedSat, Sats.fromInt(1000));
    });
  });
}
