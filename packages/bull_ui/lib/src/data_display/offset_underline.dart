import 'package:material_ui/material_ui.dart';

import '../theme/bull_tokens.dart';

/// Paints a separate rule at a known distance from each actual text baseline.
final class OffsetUnderline extends StatelessWidget {
  final String text;
  final TextStyle style;
  final Color color;
  final TextAlign textAlign;
  final bool dotted;

  const OffsetUnderline({
    super.key,
    required this.text,
    required this.style,
    required this.color,
    this.textAlign = TextAlign.start,
    this.dotted = false,
  });

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    return CustomPaint(
      foregroundPainter: _UnderlinePainter(
        text: TextSpan(text: text, style: style),
        textScaler: textScaler,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        color: color,
        dotted: dotted,
      ),
      child: Text(text, style: style, textAlign: textAlign),
    );
  }
}

final class _UnderlinePainter extends CustomPainter {
  final TextSpan text;
  final TextScaler textScaler;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final Locale? locale;
  final Color color;
  final bool dotted;

  const _UnderlinePainter({
    required this.text,
    required this.textScaler,
    required this.textAlign,
    required this.textDirection,
    required this.locale,
    required this.color,
    required this.dotted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paragraph = TextPainter(
      text: text,
      textScaler: textScaler,
      textDirection: textDirection,
      textAlign: textAlign,
      locale: locale,
    )..layout(minWidth: size.width, maxWidth: size.width);
    final paint = Paint()
      ..color = color
      ..strokeWidth = BullSizes.borderHairline;
    for (final line in paragraph.computeLineMetrics()) {
      final y = line.baseline + BullSpacing.xxs;
      final end = line.left + line.width;
      if (dotted) {
        for (var x = line.left; x + 1 <= end; x += 3) {
          canvas.drawLine(Offset(x, y), Offset(x + 1, y), paint);
        }
      } else {
        canvas.drawLine(Offset(line.left, y), Offset(end, y), paint);
      }
    }
    paragraph.dispose();
  }

  @override
  bool shouldRepaint(_UnderlinePainter oldDelegate) =>
      text != oldDelegate.text ||
      textScaler != oldDelegate.textScaler ||
      textAlign != oldDelegate.textAlign ||
      textDirection != oldDelegate.textDirection ||
      locale != oldDelegate.locale ||
      color != oldDelegate.color ||
      dotted != oldDelegate.dotted;
}
