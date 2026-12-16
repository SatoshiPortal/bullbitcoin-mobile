import 'package:material_ui/material_ui.dart';

import '../theme/bull_theme.dart';
import '../theme/bull_typography.dart';
import 'bull_text.dart';

/// The visible label of an address link. The caller owns copy and navigation.
final class BullAddressLinkLabel extends StatelessWidget {
  final String address;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  const BullAddressLinkLabel(
    this.address, {
    this.style,
    this.color,
    this.textAlign,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = color ?? context.bull.secondary;
    final textStyle =
        style ?? context.bullType.body.copyWith(fontWeight: FontWeight.w500);
    final effectiveStyle = textStyle.copyWith(
      color: textColor,
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
      decorationColor: textColor.withAlpha(120),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final label = BullText(
          _fitToWidth(address, effectiveStyle, constraints.maxWidth),
          style: effectiveStyle,
          maxLines: 1,
          overflow: TextOverflow.clip,
          textAlign: textAlign,
        );
        return constraints.minHeight == 0
            ? label
            : Align(alignment: Alignment.centerLeft, child: label);
      },
    );
  }

  static String _fitToWidth(String address, TextStyle style, double maxWidth) {
    if (address.isEmpty || _measure(address, style) <= maxWidth) return address;

    const separator = '…';
    const minChars = 5;
    if (address.length <= minChars * 2) return address;

    final maxSide = (address.length - 1) ~/ 2;
    for (int n = maxSide; n >= minChars; n--) {
      final truncated =
          '${address.substring(0, n)}$separator${address.substring(address.length - n)}';
      if (_measure(truncated, style) <= maxWidth) return truncated;
    }

    return '${address.substring(0, minChars)}$separator${address.substring(address.length - minChars)}';
  }

  static double _measure(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}
