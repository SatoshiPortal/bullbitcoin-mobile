import 'package:bull_ui/src/data_display/bull_dashed_outline.dart';
import 'package:bull_ui/src/data_display/bull_label_chip.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_shapes.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

/// The private labels of one thing, as a row that opens their editor: the
/// [title] with a red [actionLabel] on its line, and the labels as chips
/// under it, the row growing to fit them. Dashed while there are none.
/// Tapping anywhere calls [onTap].
class BullLabelsField extends StatelessWidget {
  const BullLabelsField({
    super.key,
    required this.title,
    required this.actionLabel,
    required this.labels,
    required this.onTap,
  });

  final String title;
  final String actionLabel;
  final List<String> labels;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.input);
    final empty = labels.isEmpty;
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Gap(BullSpacing.xs),
                Text(
                  actionLabel.toUpperCase(),
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.primaryText,
                  ),
                ),
              ],
            ),
            if (!empty) ...[
              const Gap(BullSpacing.xs),
              Wrap(
                spacing: BullSpacing.xs,
                runSpacing: BullSpacing.xs,
                children: [
                  for (final label in labels) BullLabelChip(label: label),
                ],
              ),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      button: true,
      label: empty ? title : '$title: ${labels.join(', ')}',
      hint: actionLabel,
      excludeSemantics: true,
      child: Material(
        color: empty ? colors.transparent : colors.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: empty ? BorderSide.none : BorderSide(color: colors.border),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: empty ? BullDashedOutline(child: body) : body,
        ),
      ),
    );
  }
}
