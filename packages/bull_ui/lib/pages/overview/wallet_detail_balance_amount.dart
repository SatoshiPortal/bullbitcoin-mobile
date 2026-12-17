import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The wallet balance on the wallet detail screen: tap switches BTC/sats,
/// long press changes the default unit, as everywhere else in the app.
class WalletDetailBalanceAmount extends StatelessWidget {
  const WalletDetailBalanceAmount({
    super.key,
    required this.balanceSat,
    this.fieldManual = false,
  });

  final int balanceSat;
  final bool fieldManual;

  @override
  Widget build(BuildContext context) {
    return BullAmount.signedSats(
      balanceSat,
      style: context.bullType.headline.copyWith(
        color: context.appColors.onPrimary,
      ),
      interactive: true,
      contentBuilder: fieldManual
          ? (context, unit, hidden) {
              final colors = context.bull;
              final style = context.bullType.transactionAmount.copyWith(
                color: colors.onPrimary,
                fontSize: 64,
                height: .95,
                letterSpacing: .5,
              );
              final unitStyle = context.bullType.transactionUnit.copyWith(
                color: Color.lerp(
                  colors.onSurfaceInkMuted,
                  colors.onPrimary,
                  .58,
                ),
                fontSize: 32,
              );
              final magnitude = bullSatsMagnitude(
                balanceSat,
                unit,
                bullDateLocale(context),
              );
              return FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    if (hidden)
                      Transform.translate(
                        offset: Offset(
                          0,
                          MediaQuery.textScalerOf(context).scale(20),
                        ),
                        child: Text('**', style: style),
                      )
                    else
                      Text(magnitude, style: style),
                    const Gap(6),
                    CustomPaint(
                      foregroundPainter: _UnitDots(
                        colors.onPrimary.withValues(alpha: .4),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(unit.code.toUpperCase(), style: unitStyle),
                      ),
                    ),
                  ],
                ),
              );
            }
          : null,
    );
  }
}

class _UnitDots extends CustomPainter {
  final Color color;
  const _UnitDots(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = color;
    for (var x = 1.0; x + 1 <= size.width; x += 4) {
      canvas.drawCircle(Offset(x, size.height - 1), 1, dot);
    }
  }

  @override
  bool shouldRepaint(_UnitDots oldDelegate) => oldDelegate.color != color;
}
