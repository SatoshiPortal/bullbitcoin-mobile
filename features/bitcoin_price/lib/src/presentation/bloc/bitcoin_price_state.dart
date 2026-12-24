part of 'bitcoin_price_bloc.dart';

@freezed
sealed class BitcoinPriceState with _$BitcoinPriceState {
  const factory BitcoinPriceState({
    AmountDisplayPreferences? amountDisplay,
    @Default(false) bool loadingPrice,
    BitcoinPriceFailure? failure,
    @Default(false) bool startupFailed,
    //
    List<String>? availableCurrencies,
    String? currency,
    double? bitcoinPrice,
  }) = _BitcoinPriceState;
  const BitcoinPriceState._();

  /// Fiat per 1 BTC from the API; must be positive to display converted amounts.
  bool get hasValidFiatRate => switch (bitcoinPrice) {
    final price? => currency != null && price > 0,
    null => false,
  };

  String? calculateFiatPrice(
    int satAmount, {
    String? currencySymbolLocale,
    String? amountOnlyLocale,
  }) {
    final rate = bitcoinPrice;
    final code = currency;
    if (rate == null || !(rate > 0) || code == null) return null;
    final fiat = rate * ConvertAmount.satsToBtc(satAmount);
    if (!fiat.isFinite) return null;
    if (amountOnlyLocale != null) {
      return NumberFormat.currency(
        locale: amountOnlyLocale,
        name: code,
        symbol: '',
        decimalDigits: 2,
      ).format(fiat).trim();
    }
    if (currencySymbolLocale != null) {
      return NumberFormat.simpleCurrency(
        locale: currencySymbolLocale,
        name: code,
      ).format(fiat);
    }
    return FormatAmount.listedFiat(satAmount, code, rate: rate);
  }
}
