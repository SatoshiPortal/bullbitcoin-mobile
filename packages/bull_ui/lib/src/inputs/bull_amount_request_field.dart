import 'package:bull_ui/src/data_display/bull_amount.dart';
import 'package:bull_ui/src/theme/bull_icon.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:bull_ui/src/theme/bull_typography.dart';
import 'package:material_ui/material_ui.dart';

import 'input_frame.dart';

/// An optional amount to request. The frame opens the caller's amount entry.
class BullAmountRequestField extends StatelessWidget {
  const BullAmountRequestField({
    super.key,
    required this.sats,
    required this.addLabel,
    required this.optionalLabel,
    required this.editLabel,
    required this.onTap,
  });

  /// The requested amount; null or zero while none is set.
  final int? sats;
  final String addLabel;
  final String optionalLabel;
  final String editLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final sats = this.sats;
    final set = sats != null && sats > 0;
    return Semantics(
      container: true,
      button: true,
      enabled: onTap != null,
      label: set ? editLabel : addLabel,
      hint: set ? null : optionalLabel,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          excludeFromSemantics: true,
          onTap: onTap,
          child: InputFrame(
            label: addLabel,
            shaded: onTap == null,
            trailing: onTap == null
                ? null
                : BullIcon(
                    BullIcons.chevronRight,
                    size: BullSizes.buttonIcon,
                    color: colors.textMuted,
                  ),
            child: set
                ? BullAmount.signedSats(
                    sats,
                    interactive: false,
                    style: context.bullType.body,
                  )
                : ExcludeSemantics(
                    child: Text(
                      optionalLabel,
                      style: context.bullType.body.copyWith(
                        color: onTap == null ? colors.text : colors.textMuted,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
