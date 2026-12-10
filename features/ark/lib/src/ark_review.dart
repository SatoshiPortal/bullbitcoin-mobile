import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/painting.dart' show TextPainter;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

/// The recipient row, as the app shows an address: one line, shortened in
/// the middle to fit, dotted underline. A long press copies it whole.
class ArkReviewAddress extends StatelessWidget {
  final String label;
  final String address;
  final String copiedMessage;

  const ArkReviewAddress({
    super.key,
    required this.label,
    required this.address,
    required this.copiedMessage,
  });

  @override
  Widget build(BuildContext context) {
    final color = context.bull.secondary;
    final style = context.bullType.body
        .copyWith(fontWeight: FontWeight.w500)
        .copyWith(
          color: color,
          decoration: TextDecoration.underline,
          decorationStyle: TextDecorationStyle.dotted,
          decorationColor: color.withAlpha(120),
        );
    void copy() {
      Clipboard.setData(ClipboardData(text: address));
      BullSnackBar.show(context, message: copiedMessage);
    }

    return BullConfirmationRow(
      title: label,
      verticalPadding: 0,
      details: Semantics(
        label: address,
        excludeSemantics: true,
        onLongPress: copy,
        child: GestureDetector(
          onLongPress: copy,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: LayoutBuilder(
              builder: (context, constraints) => Align(
                alignment: Alignment.centerRight,
                child: Text(
                  _fit(address, style, constraints.maxWidth),
                  style: style,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  textAlign: TextAlign.end,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The longest middle-shortened form that fits [width] at [style].
  static String _fit(String text, TextStyle style, double width) {
    if (text.isEmpty || _width(text, style) <= width) return text;
    const minSide = 5;
    if (text.length <= minSide * 2) return text;
    for (var side = (text.length - 1) ~/ 2; side >= minSide; side--) {
      final shortened =
          '${text.substring(0, side)}…${text.substring(text.length - side)}';
      if (_width(shortened, style) <= width) return shortened;
    }
    return '${text.substring(0, minSide)}…${text.substring(text.length - minSide)}';
  }

  static double _width(String text, TextStyle style) {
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
