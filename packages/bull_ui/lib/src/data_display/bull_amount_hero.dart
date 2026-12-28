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
  final String? unit;
  final BullAmountSign sign;
  final String? fiat;
  final String? status;
  final BullStatusTone statusTone;
  final VoidCallback? onUnitTap;
  final String? unitTooltip;
  final bool muted;
  final bool compact;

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
    this.muted = false,
    this.compact = false,
  }) : assert(onUnitTap == null || (unit != null && unitTooltip != null));

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final unitStyle =
        (compact ? type.transactionStatusUnit : type.transactionUnit).copyWith(
          color: colors.textMuted,
        );
    final amountStyle =
        (compact ? type.transactionStatusAmount : type.transactionAmount)
            .copyWith(color: muted ? colors.textMuted : colors.text);
    final caption = type.body.copyWith(color: colors.textMuted);
    final unitWidget = switch ((unit, onUnitTap)) {
      (final label?, final VoidCallback tap) => Semantics(
        button: true,
        enabled: true,
        child: Tooltip(
          message: unitTooltip ?? label,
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
                  // Under a compact amount the touch target grows upwards, so
                  // the fiat line stays close.
                  alignment: compact
                      ? AlignmentDirectional.bottomStart
                      : AlignmentDirectional.centerStart,
                  child: OffsetUnderline(
                    text: label,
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
      (final label?, null) => Text(label, style: unitStyle),
      _ => null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              flex: 4,
              child: Text(bullSignedAmount(amount, sign), style: amountStyle),
            ),
            if (unitWidget case final unit?) ...[
              const Gap(BullSpacing.xs),
              Flexible(child: unit),
            ],
          ],
        ),
        if (fiat != null || status != null) ...[
          const Gap(BullSpacing.xs),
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
          ),
        ],
      ],
    );
  }
}
