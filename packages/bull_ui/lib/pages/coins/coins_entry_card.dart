import 'dart:ui' show Clip, Offset;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        BoxShadow,
        Canvas,
        CustomPaint,
        CustomPainter,
        InkWell,
        Paint,
        PaintingStyle,
        Rect,
        Semantics,
        Size,
        StrokeCap;

import '../overview/wallet_detail_scaffold.dart' show walletDetailInset;

/// The Bitcoin wallet's entry to the Coins page.
class CoinsEntryCard extends StatelessWidget {
  const CoinsEntryCard({
    super.key,
    required this.label,
    required this.subtitle,
    required this.onOpen,
    this.fieldManual = false,
  });

  final String label;
  final Widget? subtitle;
  final VoidCallback onOpen;
  final bool fieldManual;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(context.bullShapes.card);
    final subtitle = this.subtitle;
    if (fieldManual) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          walletDetailInset,
          8,
          walletDetailInset,
          0,
        ),
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: onOpen,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: context.bull.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  CustomPaint(
                    size: const Size.square(18),
                    painter: _CoinsGlyph(context.bull.onSurface),
                  ),
                  const Gap(14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BullText(
                          label,
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle != null) ...[const Gap(1), subtitle],
                      ],
                    ),
                  ),
                  const Gap(14),
                  BullIcon(
                    BullIcons.chevronRight,
                    size: 18,
                    color: context.bull.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: context.appColors.scrim,
              offset: const Offset(0, 1),
              blurRadius: 3,
            ),
          ],
        ),
        child: BullBorderedTile(
          backgroundColor: context.appColors.cardBackground,
          padding: EdgeInsets.zero,
          onTap: onOpen,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: radius),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 4, color: context.appColors.bitcoinOrange),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          BullIcon(
                            BullIcons.accountTree,
                            size: 24,
                            color: context.appColors.bitcoinOrange,
                          ),
                          const Gap(12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                BullText(
                                  label,
                                  style: context.bullType.body
                                      .copyWith(fontWeight: FontWeight.w500)
                                      .copyWith(fontWeight: FontWeight.w600),
                                ),
                                if (subtitle != null) ...[
                                  const Gap(2),
                                  subtitle,
                                ],
                              ],
                            ),
                          ),
                          BullIcon(
                            BullIcons.chevronRight,
                            size: 22,
                            color: context.appColors.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CoinsGlyph extends CustomPainter {
  final Color ink;
  const _CoinsGlyph(this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(9, 9), 6, paint);
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(15, 15), radius: 6),
      -1.66,
      4.88,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_CoinsGlyph oldDelegate) => oldDelegate.ink != ink;
}
