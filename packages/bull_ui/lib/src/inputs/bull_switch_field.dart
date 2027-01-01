import 'package:material_ui/material_ui.dart';

import '../controls/bull_switch.dart';
import '../layout/gap.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'input_frame.dart';

/// A named switch for forms with boxed fields. Settings lists use their own rows.
final class BullSwitchField extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? helper;

  const BullSwitchField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.helper,
  });

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        canRequestFocus: false,
        excludeFromSemantics: true,
        onTap: change == null ? null : () => change(!value),
        child: InputFrame(
          shaded: change == null,
          helper: helper,
          contentVerticalInset: (BullSizes.input - BullSizes.touchTarget) / 2,
          child: Row(
            children: [
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    label,
                    style: context.bullType.body.copyWith(
                      color: context.bull.text,
                    ),
                  ),
                ),
              ),
              const Gap(BullSpacing.sm),
              BullSwitch(value: value, onChanged: change, semanticLabel: label),
            ],
          ),
        ),
      ),
    );
  }
}
