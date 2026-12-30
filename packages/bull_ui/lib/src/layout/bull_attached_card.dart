import 'package:bull_ui/src/data_display/bull_wallet_badge.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Paints a card surface whose top or bottom edge can seamlessly attach to a
/// neighbour without double borders or Flutter's uniform-border assertion.
class BullAttachedCard extends StatelessWidget {
  const BullAttachedCard({
    super.key,
    required this.backgroundColor,
    required this.borderColor,
    required this.radius,
    required this.child,
    this.attachTop = false,
    this.attachBottom = false,
    this.topHairlineColor,
  }) : assert(!(attachTop && attachBottom));

  /// Shared leading column width for aligned direction labels (`FROM` / `TO`)
  /// across [BullTransferPairCard] and [BullPaymentDestinationInput].
  static const double directionLabelWidth = 48;

  /// Shared wallet badge size inside transfer cards and pickers.
  static const double walletBadgeSize = BullWalletMarker.defaultSize;

  final Color backgroundColor;
  final Color borderColor;
  final double radius;
  final Widget child;
  final bool attachTop;
  final bool attachBottom;
  final Color? topHairlineColor;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.vertical(
      top: attachTop ? Radius.zero : Radius.circular(radius),
      bottom: attachBottom ? Radius.zero : Radius.circular(radius),
    );
    const stroke = BullSizes.borderHairline;
    return CustomPaint(
      foregroundPainter: _AttachedBorderPainter(
        borderColor: borderColor,
        topHairlineColor: topHairlineColor,
        radius: radius,
        strokeWidth: stroke,
        attachTop: attachTop,
        attachBottom: attachBottom,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: ColoredBox(
          color: backgroundColor,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              stroke,
              stroke,
              stroke,
              attachBottom ? 0 : stroke,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _AttachedBorderPainter extends CustomPainter {
  const _AttachedBorderPainter({
    required this.borderColor,
    required this.topHairlineColor,
    required this.radius,
    required this.strokeWidth,
    required this.attachTop,
    required this.attachBottom,
  });

  final Color borderColor;
  final Color? topHairlineColor;
  final double radius;
  final double strokeWidth;
  final bool attachTop;
  final bool attachBottom;

  @override
  void paint(Canvas canvas, Size size) {
    final half = strokeWidth / 2;
    final left = half;
    final right = size.width - half;
    final top = half;
    final bottom = size.height - half;
    final r = (radius - half).clamp(0.0, size.shortestSide / 2);

    final paint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    if (!attachTop && !attachBottom) {
      canvas.drawRRect(
        RRect.fromLTRBR(left, top, right, bottom, Radius.circular(r)),
        paint,
      );
      return;
    }

    final path = Path();
    if (attachBottom) {
      path
        ..moveTo(left, size.height)
        ..lineTo(left, top + r)
        ..arcToPoint(Offset(left + r, top), radius: Radius.circular(r))
        ..lineTo(right - r, top)
        ..arcToPoint(Offset(right, top + r), radius: Radius.circular(r))
        ..lineTo(right, size.height);
      canvas.drawPath(path, paint);
      return;
    }

    path
      ..moveTo(left, 0)
      ..lineTo(left, bottom - r)
      ..arcToPoint(
        Offset(left + r, bottom),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(right - r, bottom)
      ..arcToPoint(
        Offset(right, bottom - r),
        radius: Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(right, 0);
    canvas.drawPath(path, paint);

    final hairline = topHairlineColor;
    if (hairline != null) {
      final dividerPaint = Paint()
        ..color = hairline
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      canvas.drawLine(Offset(left, top), Offset(right, top), dividerPaint);
    }
  }

  @override
  bool shouldRepaint(_AttachedBorderPainter oldDelegate) =>
      borderColor != oldDelegate.borderColor ||
      topHairlineColor != oldDelegate.topHairlineColor ||
      radius != oldDelegate.radius ||
      strokeWidth != oldDelegate.strokeWidth ||
      attachTop != oldDelegate.attachTop ||
      attachBottom != oldDelegate.attachBottom;
}
