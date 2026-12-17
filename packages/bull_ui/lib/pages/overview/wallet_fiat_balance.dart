import 'package:bull_ui/bull_ui.dart';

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
  });

  final String? formattedAmount;
  final bool hideAmounts;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final amount = formattedAmount;
    if (amount == null) return const SizedBox.shrink();
    return Text(
      hideAmounts ? '** ${amount.split(' ').last}' : amount,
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
    required this.tooltip,
    required this.currency,
    required this.currencies,
    required this.onCurrencyChanged,
    this.loading,
    this.frameBuilder,
  });

  final String? formattedAmount;
  final bool hideAmounts;
  final String tooltip;
  final String currency;
  final List<WalletFiatCurrency> currencies;
  final ValueChanged<String> onCurrencyChanged;
  final Widget? loading;
  final Widget Function(BuildContext, Widget)? frameBuilder;

  @override
  Widget build(BuildContext context) {
    final amount =
        loading ??
        WalletFiatAmount(
          formattedAmount: formattedAmount,
          hideAmounts: hideAmounts,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
          color: context.bull.onPrimary,
        );
    final border = context.bull.border.withValues(alpha: 0.3);
    return BullPickerMenu<String>(
      tooltip: tooltip,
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(context.bullShapes.button),
              border: Border.all(color: border),
              color: border,
            ),
            child: amount,
          ),
    );
  }
}
