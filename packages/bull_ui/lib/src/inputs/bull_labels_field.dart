import 'package:bull_ui/src/data_display/bull_label_chip.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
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
            hasMutedValue: empty,
            child: empty
                ? Text(actionLabel, style: inputHintStyle(context))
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
