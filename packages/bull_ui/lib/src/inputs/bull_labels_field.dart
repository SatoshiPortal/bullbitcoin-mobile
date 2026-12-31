import 'package:bull_ui/src/data_display/bull_label_chip.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

import 'input_frame.dart';

/// The private labels of one item, in a frame that opens their editor.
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
    final empty = labels.isEmpty;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      onTap: onTap,
      label: empty ? title : '$title: ${labels.join(', ')}',
      hint: actionLabel,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          excludeFromSemantics: true,
          onTap: onTap,
          child: InputFrame(
            label: title,
            shaded: onTap == null,
            trailing: !empty && onTap != null
                ? BullIcon(
                    BullIcons.chevronRight,
                    size: BullSizes.buttonIcon,
                    color: colors.textMuted,
                  )
                : null,
            child: empty
                ? Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      actionLabel.toUpperCase(),
                      style: context.bullType.sectionLabel.copyWith(
                        color: colors.primaryText,
                        decoration: TextDecoration.underline,
                        decorationColor: colors.primaryText,
                      ),
                    ),
                  )
                : Wrap(
                    spacing: BullSpacing.xs,
                    runSpacing: BullSpacing.xs,
                    children: [
                      for (final label in labels) BullLabelChip(label: label),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
