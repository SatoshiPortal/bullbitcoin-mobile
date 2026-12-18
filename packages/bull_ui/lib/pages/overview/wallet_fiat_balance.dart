import 'dart:math' as math;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Offset, Transform;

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
    this.underlineCurrency = false,
  });

  final String? formattedAmount;
  final bool hideAmounts;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;
  final bool underlineCurrency;

  @override
  Widget build(BuildContext context) {
    final amount = formattedAmount;
    if (amount == null) return const SizedBox.shrink();
    final split = amount.lastIndexOf(' ');
    if (underlineCurrency && split > 0 && split < amount.length - 1) {
      return Text.rich(
        TextSpan(
          text: hideAmounts ? '** ' : amount.substring(0, split + 1),
          children: [
            TextSpan(
              text: amount.substring(split + 1),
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
    this.fieldManual = false,
  });

  final String? formattedAmount;
  final bool hideAmounts;
  final String tooltip;
  final String currency;
  final List<WalletFiatCurrency> currencies;
  final ValueChanged<String> onCurrencyChanged;
  final Widget? loading;
  final Widget Function(BuildContext, Widget)? frameBuilder;
  final bool fieldManual;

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
              ? Color.lerp(
                  context.bull.onSurfaceInkMuted,
                  context.bull.onPrimary,
                  .58,
                )
              : context.bull.onPrimary,
          underlineCurrency: fieldManual,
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
          (fieldManual
              ? _detailFrame(context, amount)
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

  Widget _detailFrame(BuildContext context, Widget child) {
    if (child is! WalletFiatAmount) return child;
    final line = context.bullType.body;
    final height =
        MediaQuery.textScalerOf(context).scale(line.fontSize ?? 15) *
        (line.height ?? 1.4);
    return Transform.translate(
      offset: Offset(0, -math.max(0.0, (48 - height) / 2 - 2)),
      child: child,
    );
  }
}
