import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Text truncated in its middle to fit one line, or shown whole on as many
/// lines as it needs when [wrap]; the caller owns clipboard and explorer
/// operations.
class ReceiveAddressText extends StatelessWidget {
  const ReceiveAddressText(
    this.data, {
    super.key,
    this.style,
    this.color,
    this.textAlign,
    this.wrap = false,
    required this.onOpen,
    required this.onCopy,
  });

  final String data;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  /// Shows [data] whole, wrapped, where every character has to be readable
  /// in place (an address to verify before paying to it).
  final bool wrap;
  final VoidCallback onOpen;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    // The look of every link: the accent colour, underlined.
    final textColor = color ?? context.bull.primaryText;
    final textStyle =
        style ?? context.bullType.body.copyWith(fontWeight: FontWeight.w500);
    final effectiveStyle = textStyle.copyWith(
      color: textColor,
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.solid,
      decorationColor: textColor,
    );
    return Semantics(
      button: true,
      label: data,
      excludeSemantics: true,
      onTap: onOpen,
      onLongPress: onCopy,
      child: GestureDetector(
        excludeFromSemantics: true,
        onTap: onOpen,
        onLongPress: onCopy,
        child: wrap
            ? BullText(data, style: effectiveStyle, textAlign: textAlign)
            : LayoutBuilder(
                builder: (context, constraints) {
                  final truncated = _fitToWidth(
                    data,
                    effectiveStyle,
                    constraints.maxWidth,
                  );
                  final label = BullText(
                    truncated,
                    style: effectiveStyle,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    textAlign: textAlign,
                  );
                  return constraints.minHeight == 0
                      ? label
                      : Align(alignment: Alignment.centerLeft, child: label);
                },
              ),
      ),
    );
  }

  static String _fitToWidth(String data, TextStyle style, double maxWidth) {
    if (data.isEmpty || _measure(data, style) <= maxWidth) return data;
    const separator = '…';
    const minChars = 5;
    if (data.length <= minChars * 2) return data;
    final maxSide = (data.length - 1) ~/ 2;
    for (int n = maxSide; n >= minChars; n--) {
      final truncated =
          '${data.substring(0, n)}$separator${data.substring(data.length - n)}';
      if (_measure(truncated, style) <= maxWidth) return truncated;
    }
    return '${data.substring(0, minChars)}$separator${data.substring(data.length - minChars)}';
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
