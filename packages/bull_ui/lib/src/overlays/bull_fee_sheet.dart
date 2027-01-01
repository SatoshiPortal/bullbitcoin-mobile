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
  final Widget? valueWidget;

  /// The already formatted fiat equivalent, shown under [value]. Null when
  /// there is no price or amounts are hidden.
  final String? detail;
  final Widget? detailWidget;

  const BullFeeLine({
    required this.label,
    required this.value,
    this.valueWidget,
    this.detail,
    this.detailWidget,
  });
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
    final colors = context.bull;
    final valueStyle = context.bullType.body.copyWith(
      fontWeight: emphasized ? FontWeight.w700 : FontWeight.w500,
      color: colors.onSurface,
    );
    final detailStyle = context.bullType.caption.copyWith(
      color: colors.textMuted,
    );
    final custom = line.valueWidget;
    if ((detail == null || detail.isEmpty) && line.detailWidget == null) {
      return BullDetailsTableItem(
        label: line.label,
        displayValue: line.value,
        displayWidget: custom == null
            ? null
            : DefaultTextStyle.merge(style: valueStyle, child: custom),
        emphasized: emphasized,
        mutedLabel: true,
        wideLabel: true,
      );
    }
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
            if (custom == null)
              Text(line.value, style: valueStyle, textAlign: TextAlign.end)
            else
              DefaultTextStyle.merge(
                style: valueStyle,
                textAlign: TextAlign.end,
                child: custom,
              ),
            if (line.detailWidget case final child?)
              DefaultTextStyle.merge(
                style: detailStyle,
                textAlign: TextAlign.end,
                child: child,
              )
            else if (detail != null)
              Text(detail, textAlign: TextAlign.end, style: detailStyle),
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
