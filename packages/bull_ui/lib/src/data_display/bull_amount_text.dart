import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount;

import '../inputs/input_frame.dart';

/// A read-only amount value paired with its display-styled unit.
///
/// The digits keep [style] (or inherit the surrounding text style) while [unit] uses the shared
/// display-unit typography (capitals, display font, muted, proportional to the
/// digits) and exposes one combined semantics label.
final class BullAmountText extends StatelessWidget {
  final String amount;
  final String unit;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final String? semanticsLabel;
  final bool underlineUnit;

  const BullAmountText({
    super.key,
    required this.amount,
    required this.unit,
    this.style,
    this.color,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.semanticsLabel,
    this.underlineUnit = false,
  });

  BullAmountText.sats(
    int sats, {
    super.key,
    String? locale,
    this.style,
    this.color,
    this.textAlign,
    this.maxLines,
    this.overflow,
  }) : amount = FormatAmount.satsMagnitude(sats, locale: locale),
       unit = BitcoinUnit.sats.code,
       underlineUnit = false,
       semanticsLabel = FormatAmount.sats(sats, locale: locale);

  /// An existing sats balance displayed in the host's chosen Bitcoin unit.
  BullAmountText.bitcoin(
    int sats,
    BitcoinUnit unit, {
    super.key,
    this.style,
    this.color,
    this.textAlign,
    this.maxLines,
    this.overflow,
  }) : amount = switch (unit) {
         BitcoinUnit.sats => FormatAmount.satsMagnitude(sats),
         BitcoinUnit.btc => FormatAmount.btcMagnitude(
           ConvertAmount.satsToBtc(sats),
         ),
       },
       unit = unit.code,
       underlineUnit = false,
       semanticsLabel = null;

  String get label => semanticsLabel ?? '$amount $unit';

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    final override = color;
    final valueStyle = override == null
        ? effectiveStyle
        : effectiveStyle.foreground == null
        ? effectiveStyle.copyWith(color: override)
        : effectiveStyle.copyWith(foreground: Paint()..color = override);
    final unitStyle = inputUnitStyle(context, valueStyle, unit);
    return Text.rich(
      TextSpan(
        text: '$amount ',
        children: [
          TextSpan(
            text: inputUnitText(context, unit),
            style: underlineUnit
                ? unitStyle.copyWith(
                    decoration: TextDecoration.underline,
                    decorationStyle: TextDecorationStyle.dotted,
                    decorationColor: unitStyle.color?.withValues(alpha: .51),
                  )
                : unitStyle,
          ),
        ],
      ),
      style: valueStyle,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      semanticsLabel: label,
    );
  }
}
