import '../generated/l10n/bitcoin_price_localizations.dart'
    show BitcoinPriceLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show AlignmentDirectional;

typedef WalletFiatCurrency = ({String code, String label});

/// A formatted fiat amount, with the same masking in the wallet card and chip.
class WalletFiatAmount extends StatelessWidget {
  const WalletFiatAmount({
    super.key,
    required this.formattedAmount,
    required this.hideAmounts,
    this.style,
    this.color,
    this.textAlign,
    this.currencyCode,
    this.currencyPicker = false,
  });

  final String? formattedAmount;
  final bool hideAmounts;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  /// When supplied, [formattedAmount] contains only the amount.
  final String? currencyCode;
  final bool currencyPicker;

  @override
  Widget build(BuildContext context) {
    final amount = formattedAmount;
    if (amount == null) return const SizedBox.shrink();
    if (currencyCode case final code?) {
      if (!hideAmounts) {
        return BullAmountText(
          amount: amount,
          unit: code,
          underlineUnit: currencyPicker,
          style: style,
          color: color,
          textAlign: textAlign,
        );
      }
      if (!currencyPicker) {
        return Text(
          '** $code',
          style: style?.copyWith(color: color),
          textAlign: textAlign,
        );
      }
      return Text.rich(
        TextSpan(
          text: '** ',
          children: [
            TextSpan(
              text: code,
              style: TextStyle(
                decoration: TextDecoration.underline,
                decorationStyle: TextDecorationStyle.dotted,
                decorationColor: color?.withValues(alpha: .51),
              ),
            ),
          ],
        ),
        style: style?.copyWith(color: color),
        textAlign: textAlign,
      );
    }
    final legacyCode = hideAmounts
        ? RegExp(r'[\s\u00a0\u202f]+([A-Z]{3})$')
              .firstMatch(amount.trimRight())
              ?.group(1)
        : null;
    return Text(
      hideAmounts ? (legacyCode == null ? '**' : '** $legacyCode') : amount,
      style: style?.copyWith(color: color),
      textAlign: textAlign,
    );
  }
}

/// The fiat quote and currency picker on Home and the wallet balance card.
class WalletFiatBalance extends StatelessWidget {
  const WalletFiatBalance({
    super.key,
    required this.formattedAmount,
    required this.hideAmounts,
    required this.currency,
    required this.currencies,
    required this.onCurrencyChanged,
    this.loading,
    this.frameBuilder,
    this.fieldManual = false,
    this.quoteCurrency,
  });

  final String? formattedAmount;
  final bool hideAmounts;
  final String currency;
  final List<WalletFiatCurrency> currencies;
  final ValueChanged<String> onCurrencyChanged;
  final Widget? loading;
  final Widget Function(BuildContext, Widget)? frameBuilder;
  final bool fieldManual;

  /// Currency of a detail quote; it can briefly differ from the picker value.
  final String? quoteCurrency;

  @override
  Widget build(BuildContext context) {
    final amount =
        loading ??
        WalletFiatAmount(
          formattedAmount: formattedAmount,
          hideAmounts: hideAmounts,
          style: fieldManual
              ? context.bullType.body
              : context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          color: fieldManual
              ? context.bull.walletHeroMuted
              : context.bull.onPrimary,
          currencyCode: fieldManual ? quoteCurrency ?? currency : null,
          currencyPicker: fieldManual,
        );
    final border = context.bull.border.withValues(alpha: 0.3);
    final alignQuote = fieldManual && loading == null && frameBuilder == null;
    return BullPickerMenu<String>(
      alignment: alignQuote
          ? AlignmentDirectional.topStart
          : AlignmentDirectional.center,
      tooltip: BitcoinPriceLocalizations.of(context)
          .currencySettingsDefaultFiatCurrencyLabel,
      value: currency,
      items: [
        for (final item in currencies)
          BullPickerItem(value: item.code, label: item.label),
      ],
      onChanged: (picked) {
        if (picked != currency) onCurrencyChanged(picked);
      },
      child:
          frameBuilder?.call(context, amount) ??
          (fieldManual
              ? (alignQuote
                    ? Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: amount,
                      )
                    : amount)
              : Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      context.bullShapes.button,
                    ),
                    border: Border.all(color: border),
                    color: border,
                  ),
                  child: amount,
                )),
    );
  }
}
