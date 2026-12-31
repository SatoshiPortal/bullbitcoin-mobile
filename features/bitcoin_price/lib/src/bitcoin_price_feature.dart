import 'package:bitcoin_price/src/presentation/bloc/bitcoin_price_bloc.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_pricer/bull_pricer.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

import 'domain/bitcoin_price_failure.dart';

import 'domain/usecases/get_bitcoin_price_usecase.dart';
import 'domain/usecases/read_price_currency_usecase.dart';
import 'domain/usecases/watch_bitcoin_price_amount_display_usecase.dart';
import 'domain/usecases/watch_price_currency_usecase.dart';

/// Composes the shared live fiat display.
final class BitcoinPriceFeature {
  final BitcoinPriceBloc Function() _createPrices;

  const BitcoinPriceFeature._(this._createPrices);

  factory BitcoinPriceFeature.mount({
    required ActiveEnvironmentReader environment,
    required AmountDisplayPreferencesReader amountDisplay,
    required RuntimeDisplayPreferencesReader display,
    IndexPriceReader? getIndexPrice,
  }) {
    final readCurrency = ReadPriceCurrencyUsecase(display);
    return BitcoinPriceFeature._(
      () => BitcoinPriceBloc(
        watchAmountDisplayUsecase: WatchBitcoinPriceAmountDisplayUsecase(
          amountDisplay,
        ),
        readPriceCurrencyUsecase: readCurrency,
        getBitcoinPriceUsecase: GetBitcoinPriceUsecase(
          environment: environment,
          getIndexPrice: getIndexPrice ?? Pricer.getIndexPrice,
        ),
        watchPriceCurrencyUsecase: WatchPriceCurrencyUsecase(display),
      ),
    );
  }

  Widget providePrices({required Widget child}) => BlocProvider(
    create: (_) => _createPrices()..add(const BitcoinPriceStarted()),
    child: child,
  );

  static String? watchFiatAmount(BuildContext context, int sats) => context
      .select((BitcoinPriceBloc? bloc) => bloc?.state.calculateFiatPrice(sats));

  static ({String magnitude, String code})? watchFiatQuote(
    BuildContext context,
    int sats,
  ) => context.select((BitcoinPriceBloc? bloc) {
    final state = bloc?.state;
    final code = state?.currency;
    final magnitude = FormatAmount.listedFiatMagnitude(
      sats,
      rate: state?.bitcoinPrice,
    );
    return magnitude == null || code == null
        ? null
        : (magnitude: magnitude, code: code);
  });

  /// The selected currency and its price per bitcoin, once a valid quote is
  /// known, for pages that convert amounts themselves.
  static ({String currency, double rate})? watchFiatRate(
    BuildContext context,
  ) => context.select((BitcoinPriceBloc? bloc) {
    final state = bloc?.state;
    final rate = state?.bitcoinPrice;
    final code = state?.currency;
    if (rate == null || !(rate > 0) || code == null) return null;
    return (currency: code, rate: rate);
  });

  static List<String>? watchCurrencies(BuildContext context) =>
      context.select((BitcoinPriceBloc bloc) => bloc.state.availableCurrencies);

  static Future<Result<void, BitcoinPriceFailure>> refresh(
    BuildContext context, {
    bool onlyIfUnavailable = false,
  }) => context.read<BitcoinPriceBloc>().refresh(
    onlyIfUnavailable: onlyIfUnavailable,
  );

  static Future<Result<void, BitcoinPriceFailure>> quoteInCurrency(
    BuildContext context,
    String currencyCode,
  ) => context.read<BitcoinPriceBloc>().quoteInCurrency(currencyCode);
}
