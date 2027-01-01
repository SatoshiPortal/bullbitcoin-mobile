import 'package:bitcoin_price/src/presentation/bloc/bitcoin_price_bloc.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show WalletFiatAmount;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

/// Displays a fiat amount with the caller's amount-privacy preference.
class FiatAmountText extends StatelessWidget {
  final String? formattedAmount;
  final String? currencyCode;
  final int? _sats;
  final bool hideAmounts;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  /// Shows the amount without its currency code.
  final bool amountOnly;

  const FiatAmountText({
    super.key,
    required this.formattedAmount,
    this.currencyCode,
    required this.hideAmounts,
    this.style,
    this.color,
    this.textAlign,
  }) : _sats = null,
       amountOnly = false;

  const FiatAmountText.quote(
    int sats, {
    super.key,
    required this.hideAmounts,
    this.style,
    this.color,
    this.textAlign,
    this.amountOnly = false,
  }) : _sats = sats,
       formattedAmount = null,
       currencyCode = null;

  @override
  Widget build(BuildContext context) {
    final sats = _sats;
    final quote = sats == null
        ? (amount: formattedAmount, currency: currencyCode)
        : context.select(
            (BitcoinPriceBloc bloc) => amountOnly
                ? (
                    amount: bloc.state.calculateFiatPrice(
                      sats,
                      amountOnlyLocale: bullDateLocale(context),
                    ),
                    currency: null,
                  )
                : (
                    amount: FormatAmount.listedFiatMagnitude(
                      sats,
                      rate: bloc.state.bitcoinPrice,
                    ),
                    currency: bloc.state.currency,
                  ),
          );
    return WalletFiatAmount(
      formattedAmount: !amountOnly && sats != null && quote.currency == null
          ? null
          : quote.amount,
      currencyCode: quote.currency,
      hideAmounts: hideAmounts,
      style: style,
      color: color,
      textAlign: textAlign,
    );
  }
}
