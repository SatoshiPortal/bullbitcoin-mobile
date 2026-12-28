import 'package:material_ui/material_ui.dart';

import '../buttons/bull_button.dart';
import '../data_display/bull_details_table.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_bottom_sheet.dart';
import 'bull_sheet_content.dart';

/// One fee row with an already formatted, signed display value.
final class BullFeeLine {
  final String label;
  final String value;

  /// The already formatted fiat equivalent, shown under [value]. Null when
  /// there is no price or amounts are hidden.
  final String? detail;

  const BullFeeLine({required this.label, required this.value, this.detail});
}

/// Fee breakdown, total and explanation. Open with [BullBottomSheet.show].
final class BullFeeSheet extends StatelessWidget {
  final String title;
  final List<BullFeeLine> rows;
  final BullFeeLine total;
  final List<BullFeeLine> afterTotal;
  final String explanation;

  /// Label of a Close button at the foot.
  final String? closeLabel;

  const BullFeeSheet({
    super.key,
    required this.title,
    required this.rows,
    required this.total,
    required this.explanation,
    this.afterTotal = const [],
    this.closeLabel,
  });

  Widget _item(
    BuildContext context,
    BullFeeLine line, {
    bool emphasized = false,
  }) {
    final detail = line.detail;
    if (detail == null || detail.isEmpty) {
      return BullDetailsTableItem(
        label: line.label,
        displayValue: line.value,
        emphasized: emphasized,
        mutedLabel: true,
        wideLabel: true,
      );
    }
    final colors = context.bull;
    return BullDetailsTableItem(
      label: line.label,
      emphasized: emphasized,
      mutedLabel: true,
      wideLabel: true,
      displayWidget: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.xxs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              line.value,
              textAlign: TextAlign.end,
              style: context.bullType.body.copyWith(
                fontWeight: emphasized ? FontWeight.w700 : FontWeight.w500,
                color: colors.onSurface,
              ),
            ),
            Text(
              detail,
              textAlign: TextAlign.end,
              style: context.bullType.caption.copyWith(color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullSheetContent(
      title: title,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows) ...[
            _item(context, row),
            Divider(
              height: BullSizes.borderHairline,
              color: colors.outlineVariant,
            ),
          ],
          _item(context, total, emphasized: true),
          Divider(
            height: BullSizes.borderHairline,
            color: colors.outlineVariant,
          ),
          for (final row in afterTotal) ...[
            _item(context, row),
            Divider(
              height: BullSizes.borderHairline,
              color: colors.outlineVariant,
            ),
          ],
          if (explanation.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: BullSpacing.md),
              child: Text(
                explanation,
                style: context.bullType.body.copyWith(color: colors.textMuted),
              ),
            ),
          if (closeLabel case final label?) ...[
            const SizedBox(height: BullSpacing.md),
            BullButton.secondary(
              label: label,
              uppercase: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      ),
    );
  }
}
