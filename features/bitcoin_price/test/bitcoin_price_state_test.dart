import 'package:bitcoin_price/src/presentation/bloc/bitcoin_price_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const quote = BitcoinPriceState(currency: 'EUR', bitcoinPrice: 1234.56);

  test('detail formats the localized amount separately from its currency', () {
    expect(
      quote.calculateFiatPrice(100000000, amountOnlyLocale: 'de_DE'),
      '1.234,56',
    );
  });

  test('the default wallet home quote keeps its original representation', () {
    expect(quote.calculateFiatPrice(100000000), '1,234.56 EUR');
  });
}
