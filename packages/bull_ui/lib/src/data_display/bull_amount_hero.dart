import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_status_block.dart';
import 'bull_transaction_format.dart';
import 'offset_underline.dart';

/// Signed display magnitude, a unit, and optional fiat and status caption.
final class BullAmountHero extends StatelessWidget {
  final String amount;
  final String unit;
  final BullAmountSign sign;
  final String? fiat;
  final String? status;
  final BullStatusTone statusTone;
  final VoidCallback? onUnitTap;
  final String? unitTooltip;

  const BullAmountHero({
    super.key,
    required this.amount,
    required this.unit,
    this.sign = BullAmountSign.none,
    this.fiat,
    this.status,
    this.statusTone = BullStatusTone.neutral,
    this.onUnitTap,
    this.unitTooltip,
  }) : assert(onUnitTap == null || unitTooltip != null);

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final unitStyle = type.subtitle.copyWith(color: colors.textMuted);
    final caption = type.body.copyWith(color: colors.textMuted);
    final unitWidget = switch (onUnitTap) {
      final VoidCallback tap => Semantics(
        button: true,
        child: Tooltip(
          message: unitTooltip ?? unit,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: tap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: BullSizes.touchTarget,
                  minHeight: BullSizes.touchTarget,
                ),
                child: Align(
                  widthFactor: 1,
                  heightFactor: 1,
                  alignment: AlignmentDirectional.centerStart,
                  child: OffsetUnderline(
                    text: unit,
                    style: unitStyle,
                    color: colors.textMuted,
                    dotted: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      null => Text(unit, style: unitStyle),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              flex: 4,
              child: Text(
                bullSignedAmount(amount, sign),
                style: type.display,
                textAlign: TextAlign.center,
              ),
            ),
            const Gap(BullSpacing.xs),
            Flexible(child: unitWidget),
          ],
        ),
        if (fiat != null || status != null)
          Text.rich(
            TextSpan(
              children: [
                if (fiat case final value?) TextSpan(text: value),
                if (fiat != null && status != null) const TextSpan(text: ' · '),
                if (status case final value?)
                  TextSpan(
                    text: value,
                    style: TextStyle(color: statusTone.textColor(context)),
                  ),
              ],
            ),
            style: caption,
            textAlign: TextAlign.center,
          ),
      ],
    );
  }
}
