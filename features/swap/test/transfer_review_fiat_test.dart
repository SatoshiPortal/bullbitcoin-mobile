import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/src/presentation/transfer_bloc.dart';

void main() {
  // The confirmation page now formats the raw currency and rate itself; it
  // must read exactly as the app's own formatting of the same quote.
  group('confirmation fiat matches the transfer state formatting', () {
    for (final (currency, rate) in [
      ('CAD', 98765.43),
      ('USD', 1234.5),
      ('EUR', 0.99),
    ]) {
      for (final sats in [1, 999, 99549, 124481, 1234567]) {
        test('$sats sats in $currency at $rate', () {
          final state = TransferState(
            exchangeRate: rate,
            fiatCurrencyCode: currency,
          );
          expect(
            FormatAmount.reviewFiat(
              sats,
              currency,
              rate: rate,
              showAmount: true,
            ),
            state.formattedFiatOf(sats),
          );
        });
      }
    }

    test('no price or currency shows nothing on both sides', () {
      expect(const TransferState().formattedFiatOf(1000), isNull);
      expect(
        FormatAmount.reviewFiat(1000, 'CAD', rate: null, showAmount: true),
        isNull,
      );
    });
  });
}
