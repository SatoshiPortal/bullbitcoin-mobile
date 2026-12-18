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

  const BullFeeLine({required this.label, required this.value});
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

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullSheetContent(
      title: title,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows) ...[
            BullDetailsTableItem(
              label: row.label,
              displayValue: row.value,
              mutedLabel: true,
              wideLabel: true,
            ),
            Divider(
              height: BullSizes.borderHairline,
              color: colors.outlineVariant,
            ),
          ],
          BullDetailsTableItem(
            label: total.label,
            displayValue: total.value,
            emphasized: true,
            mutedLabel: true,
            wideLabel: true,
          ),
          Divider(
            height: BullSizes.borderHairline,
            color: colors.outlineVariant,
          ),
          for (final row in afterTotal) ...[
            BullDetailsTableItem(
              label: row.label,
              displayValue: row.value,
              mutedLabel: true,
              wideLabel: true,
            ),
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
